"""pagecopy_mt_06_gc.py <root> <db file> [key=value ...] - MT-06, MT-07, MT-08 and MT-09 of
PAGE-COPY-MT-TEST-PLAN-2026-12-20.md: garbage collection, sweep and backout while readers scan.

The GC policy comes from the root (GCPolicy = background / cooperative / combined; Classic is cooperative).
Writers: transfers inside blocks of 16 records (the sum of a block and of the table do not change) and mass
updates of a range of blocks (VER + 1) that leave many back versions. An "old snapshot" transaction keeps the
oldest snapshot for some seconds and then commits: a lot of garbage becomes collectable at once, the readers
start together right after that.
Options:
  sweep=N     sweep (this process, service manager) every N seconds, 0 = never; for a parallel sweep use a root
              with ParallelWorkers > 1 (the service switch of this driver is refused in embedded use)
  backout=1   writers roll back 40 % of the transactions; a part of them are big (20 000 changes, no auto undo);
              a killer drops the connection of a random writer every 10 s (the transaction becomes dead)
Readers (SNAPSHOT, READ COMMITTED READ CONSISTENCY): count and sum of the table (full scan, index range) and of
hot blocks (oracle O1); SNAPSHOT: the hash of hot blocks with the copy equals an explicit cursor (O2).
At the end: the record versions of the table after one sweep must be 0 (gstat -r).
Options: seconds, rows, writers, readers, iso, page_size, seed, create, old_snapshot (seconds), sweep, workers,
backout."""
import random
import sys
import threading
import time

import pagecopy_mt_common as mt

root, db, opt = mt.parse_args(sys.argv, {"seconds": 60.0, "rows": 100000, "writers": 4, "readers": 8,
                                         "iso": ["SN", "RCC"], "page_size": 8192, "seed": 1, "create": 1,
                                         "old_snapshot": 8.0, "sweep": 0.0, "workers": 0, "backout": 0,
                                         "diag": 0, "kill": 1})
mt.init(root)
rep = mt.Report("MT-06", opt)
BLK = 16
HOT = list(range(100, 132))
ROWS = opt["rows"]
NBLK = ROWS // BLK
if opt["create"]:
    mt.create_db(db, opt["page_size"])
con = mt.connect(db)
cur = con.cursor()
if opt["create"]:
    cur.execute("create table acc (id bigint not null, blk integer not null, amount bigint, ver integer, "
                "pad varchar(200), constraint acc_pk primary key (id))")
    cur.execute("create index acc_blk on acc (blk)")
    con.commit()
    cur.execute("""execute block as declare i integer = 0;
    begin
      while (i < %d) do
      begin
        insert into acc values (:i, :i / %d, 1000, 0, lpad('', 150 + mod(:i, 40), uuid_to_char(gen_uuid())));
        i = i + 1;
      end
    end""" % (ROWS, BLK))
    con.commit()
cur.execute("select count(*), sum(amount) from acc")
COUNT0, SUM0 = cur.fetchone()
con.commit()
sent = mt.Sentinel(con, rep, db, create=bool(opt["create"]))
stats0 = mt.page_copy_stats(cur)
cur.execute("select mon$attachment_id from mon$attachments where mon$attachment_id = current_connection")
con.commit()
STOP = mt.stop_time(opt["seconds"])
start_gate = threading.Event()
writer_attachments = {}
wa_lock = threading.Lock()
tra_log = {}             # diag=1: transaction number -> what the writer did and how it ended
DIAG = []                # diag=1: details of the wrong sums


def tra_mark(k, what):
    """diag=1: remember the number of the current transaction of the cursor k."""
    if not opt["diag"]:
        return None
    k.execute("select current_transaction from rdb$database")
    n = k.fetchone()[0]
    with wa_lock:
        tra_log[n] = what
    return n


def tra_end(n, how):
    if n is not None:
        with wa_lock:
            tra_log[n] = tra_log.get(n, "?") + " -> " + how

Q_FULL = "select count(*), sum(amount) from acc"
Q_RANGE = "select count(*), sum(amount) from acc where id >= 0 plan (acc index (acc_pk))"
# diag=2: the same full and index scans, but grouped by block: a wrong block is caught with the versions
# (id:amount:ver:transaction of the version) that this scan read
Q_GRP = ("select blk, sum(amount), count(*), list(id || ':' || amount || ':' || ver || ':' || rdb$record_version, ' ') "
         "from acc %s group by blk having sum(amount) <> %d or count(*) <> %d %s")
Q_FULL2 = Q_GRP % ("", BLK * 1000, BLK, "")
Q_RANGE2 = Q_GRP % ("where id >= 0", BLK * 1000, BLK, "plan (acc index (acc_pk))")
Q_BLK = ("select count(*), sum(amount), sum(mod(hash(id || ':' || amount || ':' || ver), 1000000007)) "
         "from acc where blk = ? plan (acc index (acc_blk))")
Q_BLK_REF = """execute block (b integer = ?) returns (c bigint, s bigint, h bigint) as
  declare i bigint; declare a bigint; declare v integer;
  declare cr cursor for (select id, amount, ver from acc where blk = :b plan (acc index (acc_blk)));
begin c = 0; s = 0; h = 0;
  open cr;
  while (1 = 1) do
  begin
    fetch cr into :i, :a, :v;
    if (row_count = 0) then leave;
    c = c + 1; s = s + a; h = h + mod(hash(i || ':' || a || ':' || v), 1000000007);
  end
  close cr; suspend;
end"""


def writer(seed):
    rnd = random.Random(seed)
    c = None
    tn = None
    while time.time() < STOP:
        try:
            tn = None
            if c is None:
                c = mt.connect(db)
                c.main_transaction.default_tpb = mt.tpb("RCC")
                k = c.cursor()
                k.execute("select current_connection from rdb$database")
                with wa_lock:
                    writer_attachments[seed] = k.fetchone()[0]
                c.commit()
            r = rnd.random()
            if opt["backout"] and r < 0.05:
                # a big transaction without the undo log, rolled back: its versions become dead (backout)
                c.begin(tpb=mt.DRV.TPB(isolation=mt.DRV.Isolation.READ_COMMITTED_READ_CONSISTENCY,
                                       no_auto_undo=True).get_buffer())
                lo = rnd.randrange(NBLK - 1300)
                tn = tra_mark(k, "big %d..%d" % (lo, lo + 1250))
                k.execute("update acc set ver = ver + 1, amount = amount + 1 where blk between ? and ?",
                          (lo, lo + 1250))
                tra_end(tn, "updated")
                time.sleep(rnd.random())
                c.rollback()
                tra_end(tn, "rolled back")
                rep.count("big_rollback")
                continue
            if r < 0.15:
                lo = rnd.randrange(NBLK - 300)
                tn = tra_mark(k, "mass %d..%d" % (lo, lo + 250))
                k.execute("update acc set ver = ver + 1 where blk between ? and ?", (lo, lo + 250))
                rep.count("mass_update")
            else:
                blk = rnd.choice(HOT) if rnd.random() < 0.5 else rnd.randrange(NBLK)
                a, b = blk * BLK + rnd.randrange(BLK), blk * BLK + rnd.randrange(BLK)
                d = rnd.randint(1, 50)
                tn = tra_mark(k, "move %d: %d -> %d" % (d, a, b))
                k.execute("update acc set amount = amount - ?, ver = ver + 1 where id = ?", (d, a))
                k.execute("update acc set amount = amount + ?, ver = ver + 1 where id = ?", (d, b))
            if rnd.random() < (0.4 if opt["backout"] else 0.1):
                c.rollback()
                tra_end(tn, "rolled back")
                rep.count("writer_rollback")
            else:
                c.commit()
                tra_end(tn, "committed")
                rep.count("writer_commit")
        except Exception as exc:     # noqa: BLE001
            text = str(exc).lower()
            if "connection shutdown" in text or "connection lost" in text or "killed" in text or \
                    "terminated" in text or "network" in text:
                rep.count("writer_killed")
                tra_end(tn, "killed: " + text.splitlines()[0][:50])
                try:
                    c.close()
                except Exception:    # noqa: BLE001
                    pass
                c = None
                continue
            tra_end(tn, "error: " + text.splitlines()[0][:50])
            if not mt.is_expected_error(exc):
                rep.violation("writer error", exc)
            rep.error("writer", exc)
            try:
                c.rollback()
            except Exception:        # noqa: BLE001
                pass
    if c is not None:
        c.close()


def old_snapshot():
    c = mt.connect(db)
    k = c.cursor()
    while time.time() < STOP - 3:
        c.begin(tpb=mt.tpb("SN"))
        k.execute("select count(*) from rdb$database")
        k.fetchone()
        time.sleep(opt["old_snapshot"])
        start_gate.clear()
        c.commit()               # the garbage of the last seconds becomes collectable
        start_gate.set()         # the readers start together now
        rep.count("old_snapshot_released")
        time.sleep(1)
    start_gate.set()
    c.close()


def killer():
    c = mt.connect(db)
    k = c.cursor()
    rnd = random.Random(7)
    while time.time() < STOP - 3:
        time.sleep(10)
        with wa_lock:
            ids = list(writer_attachments.values())
        if not ids:
            continue
        try:
            k.execute("delete from mon$attachments where mon$attachment_id = ?", (rnd.choice(ids),))
            c.commit()
            rep.count("kills")
        except Exception as exc:     # noqa: BLE001
            rep.error("killer", exc)
            c.rollback()
    c.close()


def sweeper():
    while time.time() < STOP - opt["sweep"]:
        time.sleep(opt["sweep"])
        t0 = time.time()
        try:
            mt.sweep(db)     # parallel sweep: ParallelWorkers in firebird.conf of the root
            rep.count("sweeps")
            took = time.time() - t0
            rep.info["sweep_max_s"] = max(rep.info.get("sweep_max_s", 0), round(took, 1))
        except Exception as exc:     # noqa: BLE001
            rep.violation("sweep error", exc)


def diagnose(c, iso, row):
    """diag=1: in the same transaction (the same snapshot for SN) find the wrong blocks and the
    transactions that wrote the visible versions of their records."""
    k = c.cursor()
    k.execute("select current_transaction, rdb$get_context('SYSTEM', 'SNAPSHOT_NUMBER') from rdb$database")
    me, snap = k.fetchone()
    k.execute("select blk, sum(amount) - %d, count(*) from acc group by blk having sum(amount) <> %d or count(*) <> %d"
              % (BLK * 1000, BLK * 1000, BLK))
    blocks = [tuple(int(x) for x in r) for r in k.fetchall()][:5]
    recs = []
    for b, _, _ in blocks[:3]:
        k.execute("select id, amount, ver, rdb$record_version from acc where blk = ? plan (acc natural)", (b,))
        recs.append([tuple(int(x) for x in r) for r in k.fetchall()])
    k.close()
    with wa_lock:
        DIAG.append({"t": round(time.time() - STOP + opt["seconds"], 1), "iso": iso, "row": [int(x) for x in row],
                     "reader_tra": me, "snapshot": snap, "blocks": blocks, "records": recs})


def reader(seed, iso):
    rnd = random.Random(seed)
    c = mt.connect(db)
    c.main_transaction.default_tpb = mt.tpb(iso)
    kf, kr, kb, kref = (c.cursor() for _ in range(4))
    while time.time() < STOP:
        start_gate.wait(timeout=2)
        try:
            for q, k in ((Q_FULL, kf), (Q_RANGE, kr)):
                sent.check(c, iso)       # spread over the transaction: a touch can fall between two checks
                if opt["diag"] == 2:
                    k.execute(Q_FULL2 if q is Q_FULL else Q_RANGE2)
                    bad = [tuple(str(x) for x in r) for r in k.fetchall()]
                    if bad:
                        rep.violation("O1 table", (iso, q[:40], "wrong blocks", len(bad)))
                        k.execute("select current_transaction, rdb$get_context('SYSTEM', 'SNAPSHOT_NUMBER') "
                                  "from rdb$database")
                        me, snap = k.fetchone()
                        with wa_lock:
                            DIAG.append({"t": round(time.time() - STOP + opt["seconds"], 1), "iso": iso,
                                         "query": "full" if q is Q_FULL else "index", "reader_tra": me,
                                         "snapshot": snap, "bad": bad[:3]})
                    continue
                k.execute(q)
                row = tuple(k.fetchone())
                if row != (COUNT0, SUM0):
                    rep.violation("O1 table", (iso, q[:40], row))
                    if opt["diag"]:
                        diagnose(c, iso, row)
            for _ in range(5):
                sent.check(c, iso)
                blk = rnd.choice(HOT)
                kb.execute(Q_BLK, (blk,))
                row = tuple(kb.fetchone())
                if row[:2] != (BLK, BLK * 1000):
                    rep.violation("O1 block", (iso, blk, row))
                if iso == "SN":
                    kref.execute(Q_BLK_REF, (blk,))
                    if tuple(kref.fetchone()) != row:
                        rep.violation("O2 block", (blk, row))
            sent.check(c, iso)
            rep.count("reads_" + iso)
            c.commit()
        except Exception as exc:     # noqa: BLE001
            rep.violation("reader error", exc)
            try:
                c.rollback()
            except Exception:        # noqa: BLE001
                pass
    c.close()


targets = [(mt.guarded(rep, "writer")(writer), (opt["seed"] * 1000 + i,)) for i in range(opt["writers"])]
targets.append((mt.guarded(rep, "old_snapshot")(old_snapshot), ()))
targets.append((mt.guarded(rep, "sentinel")(sent.toucher), ()))
if opt["sweep"]:
    targets.append((mt.guarded(rep, "sweeper")(sweeper), ()))
if opt["backout"] and opt["kill"]:
    targets.append((mt.guarded(rep, "killer")(killer), ()))
for i in range(opt["readers"]):
    targets.append((mt.guarded(rep, "reader")(reader), (opt["seed"] * 1000 + 100 + i,
                                                         opt["iso"][i % len(opt["iso"])])))
mt.run_threads(targets)

cur.execute("select count(*), sum(amount) from acc")
final = tuple(cur.fetchone())
if final != (COUNT0, SUM0):
    rep.violation("final state", final)
cur.execute("select r.mon$record_purges, r.mon$record_expunges, r.mon$record_backouts, r.mon$backversion_reads "
            "from mon$database d join mon$record_stats r on r.mon$stat_id = d.mon$stat_id")
rep.info["record_stats"] = [int(x) for x in cur.fetchone()]
con.commit()
delta = mt.stats_delta(mt.page_copy_stats(cur), stats0)
con.commit()
rep.info["versions_before_sweep"] = mt.record_versions(db, ["ACC"])
mt.sweep(db)
versions = mt.record_versions(db, ["ACC"])
rep.info["versions_after_sweep"] = versions
if versions.get("ACC"):
    rep.violation("back versions left after sweep", versions)
con.close()
rep.info["stats"] = delta
extra_ok = True
if mt.page_copy_on() and delta is not None and (delta["copies"] == 0 or delta["taken"] == 0):
    rep.info["no_copies"] = True
    extra_ok = False
need = {"writer_commit": 1, "old_snapshot_released": 1, "mass_update": 1, "sentinel_touches": 2}
for iso in opt["iso"]:
    need["reads_" + iso] = 1
if opt["sweep"]:
    need["sweeps"] = 1
if opt["backout"]:
    need["big_rollback"] = 1
    if opt["kill"]:
        need["kills"] = 1
if opt["diag"]:
    for d in DIAG:
        d["writers"] = {}
        for recs in d.get("records", []):
            for r in recs:
                d["writers"][r[3]] = tra_log.get(r[3], "not logged")
        for b in d.get("bad", []):
            for item in b[3].split():
                n = int(item.split(":")[3])
                d["writers"][n] = tra_log.get(n, "not logged")
    rep.info["diag"] = DIAG[:10]
rep.finish(require=need, extra_ok=extra_ok)
