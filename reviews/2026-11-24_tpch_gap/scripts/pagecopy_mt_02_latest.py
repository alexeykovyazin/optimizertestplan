"""pagecopy_mt_02_latest.py <root> <db file> [key=value ...] - MT-02 of PAGE-COPY-MT-TEST-PLAN-2026-12-20.md:
READ COMMITTED without READ CONSISTENCY (the root must have ReadConsistency = 0), oracle O4.

Every record has a counter CTR that only grows. A writer adds 1 to some counters (RETURNING gives the new
value), notes the value as "pending" before the commit and as "committed" after the commit. Some writer
transactions write a negative "poison" value and roll back. A committer commits without a pause, so the
global commit number changes all the time (the copy is valid only while it is the same).
A reader notes the committed values before a statement and the pending values after it; every counter it
reads must lie between them, and it must never be negative. Queries: full scan, index order, a small PK range
of hot records run again and again with one prepared statement (the copy lives between the openings).
Reader modes: RCV, RCN with WAIT (lock time-out 5 s) and NO WAIT. RCN may read a committed version without a
wait where the old way waits (a known difference); it must still stay in the bounds.
Options: seconds, rows, writers, readers, modes (RCV,RCV0,RCN,RCN0: 0 = NO WAIT), page_size, seed, create."""
import random
import sys
import threading
import time

import pagecopy_mt_common as mt

root, db, opt = mt.parse_args(sys.argv, {"seconds": 60.0, "rows": 50000, "writers": 4, "readers": 8,
                                         "modes": ["RCV", "RCN", "RCV0", "RCN0"], "page_size": 8192,
                                         "seed": 1, "create": 1})
mt.init(root)
rep = mt.Report("MT-02", opt)

ROWS = opt["rows"]
HOT_FROM, HOT_TO = 1000, 1063
if opt["create"]:
    mt.create_db(db, opt["page_size"])
con = mt.connect(db)
cur = con.cursor()
if opt["create"]:
    cur.execute("create table cnt (id integer not null, ctr bigint, pad varchar(150), "
                "constraint cnt_pk primary key (id))")
    cur.execute("create table tick (id integer not null primary key, n bigint)")
    con.commit()
    cur.execute("""execute block as declare i integer = 0;
    begin
      while (i < %d) do
      begin insert into cnt values (:i, 0, lpad('', 100 + mod(:i, 40), uuid_to_char(gen_uuid()))); i = i + 1; end
      insert into tick values (1, 0);
    end""" % ROWS)
    con.commit()
cur.execute("select count(*), min(ctr) from cnt")
if tuple(cur.fetchone()) != (ROWS, 0):
    raise SystemExit("MT-02 needs a new database (create=1)")
con.commit()
stats0 = mt.page_copy_stats(cur)
con.commit()

lock = threading.Lock()
committed = {}       # id -> highest value known to be committed
pending = {}         # id -> highest value written by a transaction that may commit
STOP = mt.stop_time(opt["seconds"])

QUERIES = {
    "full": ("select id, ctr from cnt", None),
    "order": ("select id, ctr from cnt plan (cnt order cnt_pk) order by id", None),
    "hot": ("select id, ctr from cnt where id between ? and ? plan (cnt index (cnt_pk))", (HOT_FROM, HOT_TO)),
}


def writer(seed):
    rnd = random.Random(seed)
    c = mt.connect(db)
    c.main_transaction.default_tpb = mt.tpb("RCV", lock_timeout=5)
    k = c.cursor()
    while time.time() < STOP:
        ids = sorted({rnd.randint(HOT_FROM, HOT_TO) if rnd.random() < 0.6 else rnd.randrange(ROWS)
                      for _ in range(rnd.randint(1, 5))})
        try:
            if rnd.random() < 0.2:
                for i in ids:
                    k.execute("update cnt set ctr = -(ctr + 1000000) where id = ?", (i,))
                time.sleep(rnd.random() * 0.002)
                c.rollback()
                rep.count("poison_rollback")
                continue
            got = []
            for i in ids:
                k.execute("update cnt set ctr = ctr + 1 where id = ? returning ctr", (i,))
                got.append((i, k.fetchone()[0]))
            with lock:
                for i, v in got:
                    if v > pending.get(i, 0):
                        pending[i] = v
            c.commit()
            with lock:
                for i, v in got:
                    if v > committed.get(i, 0):
                        committed[i] = v
            rep.count("writer_commit")
        except Exception as exc:     # noqa: BLE001
            if not mt.is_expected_error(exc):
                rep.violation("writer error", exc)
            rep.error("writer", exc)
            try:
                c.rollback()
            except Exception:        # noqa: BLE001
                pass
    c.close()


def committer():
    c = mt.connect(db)
    c.main_transaction.default_tpb = mt.tpb("RCV", lock_timeout=5)
    k = c.cursor()
    while time.time() < STOP:
        k.execute("update tick set n = n + 1 where id = 1")
        c.commit()
        rep.count("ticks")
    c.close()


def reader(seed, mode):
    rnd = random.Random(seed)
    iso = mode.rstrip("0")
    c = mt.connect(db)
    c.main_transaction.default_tpb = mt.tpb(iso, lock_timeout=0 if mode.endswith("0") else 5)
    cursors = {name: c.cursor() for name in QUERIES}
    while time.time() < STOP:
        name = "hot" if rnd.random() < 0.85 else rnd.choice(["full", "order"])
        sql, params = QUERIES[name]
        k = cursors[name]
        with lock:
            floor = dict(committed)
        try:
            k.execute(sql, params) if params else k.execute(sql)
            rows = k.fetchall()
        except Exception as exc:     # noqa: BLE001
            if not mt.is_expected_error(exc):
                rep.violation("reader error", (mode, exc))
            rep.error("reader " + mode, exc)
            try:
                c.rollback()
            except Exception:        # noqa: BLE001
                pass
            continue
        with lock:
            ceil = dict(pending)
        expect = (HOT_TO - HOT_FROM + 1) if name == "hot" else ROWS
        if len(rows) != expect:
            rep.violation("O4 row count " + name, (mode, len(rows), expect))
        for i, v in rows:
            lo, hi = floor.get(i, 0), ceil.get(i, 0)
            if v < 0:
                rep.violation("O4 poison seen " + name, (mode, i, v))
            elif not lo <= v <= hi:
                rep.violation("O4 bounds " + name, (mode, i, v, lo, hi))
        rep.count("reads_" + mode)
        if rnd.random() < 0.3:
            c.commit()
    if c.main_transaction.is_active():
        c.commit()
    c.close()


targets = [(mt.guarded(rep, "writer")(writer), (opt["seed"] * 1000 + i,)) for i in range(opt["writers"])]
targets.append((mt.guarded(rep, "committer")(committer), ()))
for i in range(opt["readers"]):
    targets.append((mt.guarded(rep, "reader")(reader), (opt["seed"] * 1000 + 100 + i,
                                                         opt["modes"][i % len(opt["modes"])])))
mt.run_threads(targets)

cur.execute("select id, ctr from cnt where ctr <> 0")
final = dict(cur.fetchall())
con.commit()
if final != committed:
    bad = [(i, final.get(i), committed.get(i)) for i in set(final) | set(committed) if final.get(i) != committed.get(i)]
    rep.violation("final counters differ from the writer log", bad[:10])
delta = mt.stats_delta(mt.page_copy_stats(cur), stats0)
con.commit()
con.close()
rep.info["stats"] = delta
need = {"writer_commit": 1, "ticks": 1, "poison_rollback": 1}
for m in opt["modes"]:
    need["reads_" + m] = 1
extra_ok = True
if mt.page_copy_on() and delta is not None and (delta["copies"] == 0 or delta["taken"] == 0):
    rep.info["no_copies"] = True
    extra_ok = False
rep.finish(require=need, extra_ok=extra_ok)
