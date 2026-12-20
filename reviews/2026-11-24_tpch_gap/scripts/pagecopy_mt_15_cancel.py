"""pagecopy_mt_15_cancel.py <root> <db file> [key=value ...] - MT-15 of PAGE-COPY-MT-TEST-PLAN-2026-12-20.md:
cancel of a statement and a dropped connection while the statement holds a page copy.

ACC: blocks of 16 records (the sum of a block never changes), writers move amounts inside a block.
Readers (SNAPSHOT, READ COMMITTED READ CONSISTENCY) run prepared statements: full scan sum, index range of
hot blocks, a sentinel check. A canceller every 0.5..3 s takes a random reader: in 80 % it cancels the running
statement (DELETE FROM MON$STATEMENTS), in 20 % it drops the connection (DELETE FROM MON$ATTACHMENTS).
After a cancel the reader runs the same statement again in the same transaction (SNAPSHOT: the result must be
equal to the result before the cancel). After a drop the reader connects again.
Oracle O1 (sums), O2 (SNAPSHOT: repeat after cancel), the sentinel. Memory: MON$MEMORY_USED of each reader
connection after its last cancel; growth over 4x of the first value is a violation. O6.
Options: seconds, rows, writers, readers, iso, page_size, seed, create, timeout (StatementTimeout variant: the
readers set a statement timeout in ms instead of the canceller, 0 = off)."""
import random
import sys
import threading
import time

import pagecopy_mt_common as mt

root, db, opt = mt.parse_args(sys.argv, {"seconds": 60.0, "rows": 200000, "writers": 4, "readers": 8,
                                         "iso": ["SN", "RCC"], "page_size": 8192, "seed": 1, "create": 1,
                                         "timeout": 0})
mt.init(root)
rep = mt.Report("MT-15", opt)
BLK = 16
ROWS = opt["rows"]
NBLK = ROWS // BLK
HOT = list(range(100, 132))
if opt["create"]:
    mt.create_db(db, opt["page_size"])
con = mt.connect(db)
cur = con.cursor()
if opt["create"]:
    cur.execute("create table acc (id integer not null, blk integer, amount bigint, pad varchar(100), "
                "constraint acc_pk primary key (id))")
    cur.execute("create index acc_blk on acc (blk)")
    con.commit()
    cur.execute("""execute block as declare i integer = 0;
    begin
      while (i < %d) do begin insert into acc values (:i, :i / 16, 1000, lpad('', 60, 'p')); i = i + 1; end
    end""" % ROWS)
    con.commit()
sent = mt.Sentinel(con, rep, db, create=bool(opt["create"]))
TOTAL = 1000 * ROWS
stats0 = mt.page_copy_stats(cur)
con.commit()
STOP = mt.stop_time(opt["seconds"])
attachments = {}                     # reader number -> attachment id
memory = {}                          # attachment id -> [first, last]
lock = threading.Lock()

Q_FULL = "select count(*), sum(amount) from acc"
Q_HOT = "select count(*), sum(amount) from acc where blk between ? and ? plan (acc index (acc_blk))"
Q_SLOW = ("select count(*), sum(a.amount) from acc a join acc b on b.blk = a.blk "
          "where a.blk between ? and ? plan join (a index (acc_blk), b index (acc_blk))")


def cancelled(exc):
    text = str(exc).lower()
    return "cancel" in text or "timeout" in text or "time-out" in text and "lock" not in text


def dropped(exc):
    text = str(exc).lower()
    return "shutdown" in text or "killed" in text or "terminated" in text or "connection lost" in text


def writer(seed):
    rnd = random.Random(seed)
    c = mt.connect(db)
    c.main_transaction.default_tpb = mt.tpb("RCC")
    k = c.cursor()
    while time.time() < STOP:
        try:
            blk = rnd.choice(HOT) if rnd.random() < 0.5 else rnd.randrange(NBLK)
            a, b = blk * BLK + rnd.randrange(BLK), blk * BLK + rnd.randrange(BLK)
            d = rnd.randint(1, 50)
            k.execute("update acc set amount = amount - ? where id = ?", (d, a))
            k.execute("update acc set amount = amount + ? where id = ?", (d, b))
            c.commit()
            rep.count("writer_commit")
        except Exception as exc:     # noqa: BLE001
            if not mt.is_expected_error(exc):
                rep.violation("writer error", exc)
            if c.main_transaction.is_active():
                c.rollback()
    c.close()


def reader(n, iso):
    rnd = random.Random(n)
    c = None
    while time.time() < STOP:
        try:
            if c is None:
                c = mt.connect(db)
                c.main_transaction.default_tpb = mt.tpb(iso)
                k = c.cursor()
                if opt["timeout"]:
                    k.execute("set statement timeout %d" % opt["timeout"])
                k.execute("select current_connection from rdb$database")
                att = k.fetchone()[0]
                c.commit()
                with lock:
                    attachments[n] = att
                ks = {q: c.cursor() for q in ("full", "hot", "slow")}
            lo = rnd.choice(HOT)
            jobs = [("full", Q_FULL, (), (ROWS, TOTAL)),
                    ("hot", Q_HOT, (lo, lo + 3), (4 * BLK, 4 * BLK * 1000)),
                    ("slow", Q_SLOW, (lo, lo + 3), (4 * BLK * BLK, 4 * BLK * BLK * 1000))]
            for name, sql, params, want in jobs:
                before = None
                for attempt in range(3):
                    try:
                        ks[name].execute(sql, params)
                        row = tuple(ks[name].fetchone())
                        if row != want:
                            rep.violation("O1 " + name, (iso, attempt, row, want))
                        if before is not None and iso == "SN" and row != before:
                            rep.violation("O2 repeat after cancel", (name, before, row))
                        rep.count("q_ok")
                        break
                    except Exception as exc:     # noqa: BLE001
                        if dropped(exc):
                            raise
                        if not cancelled(exc):
                            raise
                        rep.count("cancelled")
                        before = want    # the repeat in the same transaction must give the right result
                sent.check(c, iso)
            c.commit()
            rep.count("reads_" + iso)
        except Exception as exc:     # noqa: BLE001
            if dropped(exc):
                rep.count("dropped")
                try:
                    c.close()
                except Exception:    # noqa: BLE001
                    pass
                c = None
                continue
            rep.violation("reader error", exc)
            try:
                if c is not None and c.main_transaction.is_active():
                    c.rollback()
            except Exception:        # noqa: BLE001
                c = None
    if c is not None:
        try:
            c.close()
        except Exception:            # noqa: BLE001
            pass


def canceller():
    rnd = random.Random(99)
    c = mt.connect(db)
    k = c.cursor()
    while time.time() < STOP - 2:
        time.sleep(rnd.uniform(0.5, 3.0))
        with lock:
            atts = list(attachments.values())
        if not atts:
            continue
        att = rnd.choice(atts)
        try:
            k.execute("select mon$memory_used from mon$memory_usage u join mon$attachments a "
                      "on a.mon$stat_id = u.mon$stat_id where a.mon$attachment_id = ?", (att,))
            row = k.fetchone()
            if row:
                m = memory.setdefault(att, [row[0], row[0]])
                m[1] = row[0]
            if rnd.random() < 0.8:
                k.execute("delete from mon$statements where mon$attachment_id = ? and mon$state = 1", (att,))
                rep.count("cancel_sent")
            else:
                k.execute("delete from mon$attachments where mon$attachment_id = ?", (att,))
                rep.count("drop_sent")
            c.commit()
        except Exception as exc:     # noqa: BLE001
            rep.error("canceller", exc)
            if c.main_transaction.is_active():
                c.rollback()
    c.close()


targets = [(mt.guarded(rep, "writer")(writer), (opt["seed"] * 1000 + i,)) for i in range(opt["writers"])]
targets.append((mt.guarded(rep, "sentinel")(sent.toucher), ()))
if not opt["timeout"]:
    targets.append((mt.guarded(rep, "canceller")(canceller), ()))
targets += [(mt.guarded(rep, "reader")(reader), (i, opt["iso"][i % len(opt["iso"])])) for i in range(opt["readers"])]
mt.run_threads(targets)
cur.execute(Q_FULL)
if tuple(cur.fetchone()) != (ROWS, TOTAL):
    rep.violation("final state", "sum changed")
con.commit()
grow = {a: m for a, m in memory.items() if m[0] and m[1] > 4 * m[0]}
rep.info["memory_samples"] = len(memory)
if grow:
    rep.violation("memory growth", grow)
delta = mt.stats_delta(mt.page_copy_stats(cur), stats0)
con.commit()
con.close()
rep.info["stats"] = delta
need = {"writer_commit": 1, "cancelled": 1}
if not opt["timeout"]:
    need["dropped"] = 1
for iso in opt["iso"]:
    need["reads_" + iso] = 1
rep.finish(require=need)
