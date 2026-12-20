"""pagecopy_mt_03_shared_snapshot.py <root> <db file> [key=value ...] - MT-03 of PAGE-COPY-MT-TEST-PLAN-2026-12-20.md,
oracle O3: exact comparison with a reader that reads the same snapshot without the copy.

The root must allow several processes on one database (ServerMode = Classic or SuperClassic, embedded).
This process (P) runs writers (as in MT-01: transfers and moves inside blocks of 16 records) and SNAPSHOT
readers. A reader takes RDB$GET_CONTEXT('SYSTEM', 'SNAPSHOT_NUMBER'), runs its queries, and sends the number
to its own helper process Q, started with FB_PAGE_COPY=0. Q starts SET TRANSACTION SNAPSHOT AT NUMBER n and
runs the same queries while the transaction of P is still active. Every result must be equal.
Options: seconds, rows, writers, readers, page_size, seed, create. Internal: role=q."""
import json
import os
import random
import subprocess
import sys
import threading
import time

import pagecopy_mt_common as mt

root, db, opt = mt.parse_args(sys.argv, {"seconds": 60.0, "rows": 100000, "writers": 6, "readers": 4,
                                         "page_size": 8192, "seed": 1, "create": 1, "role": "p"})
mt.init(root)

BLK = 16
HOT = list(range(100, 132))
QUERIES = [
    ("hot_block", "select count(*), sum(amount), sum(mod(hash(id || ':' || amount || ':' || ver), 1000000007)) "
                  "from acc where blk = ? plan (acc index (acc_blk))", "blk"),
    ("hot_join", "select count(*), sum(a.amount), sum(mod(hash(a.id || ':' || a.amount || ':' || a.ver), 1000000007)) "
                 "from hot h join acc a on a.blk = h.blk plan join (h natural, a index (acc_blk))", None),
    ("full_hash", "select count(*), sum(amount), "
                  "sum(mod(hash(id || ':' || amount || ':' || ver || ':' || pad), 1000000007)) from acc", None),
    ("bitmap", "select count(*), sum(mod(hash(id || ':' || amount || ':' || ver), 1000000007)) "
               "from acc where id >= 0 plan (acc index (acc_pk))", None),
    ("order", """execute block returns (c bigint, s bigint) as declare i bigint; declare a bigint; declare v integer;
      begin c = 0; s = 0;
        for select id, amount, ver from acc plan (acc order acc_pk) order by id into :i, :a, :v do
        begin c = c + 1; s = s + mod(hash(i || ':' || a || ':' || v), 1000000007); end
        suspend; end""", None),
    ("range_repeat", "select count(*), sum(amount), sum(mod(hash(id || ':' || ver), 1000000007)) "
                     "from acc where id between ? and ? plan (acc index (acc_pk))", "range"),
]


def run_queries(cursors, blk, rng):
    out = []
    for (name, sql, kind), k in zip(QUERIES, cursors):
        if kind == "blk":
            k.execute(sql, (blk,))
        elif kind == "range":
            k.execute(sql, rng)
        else:
            k.execute(sql)
        out.append([name, [str(x) for x in k.fetchone()]])
    return out


# ------------------------------------------------------------------ helper process Q (no copy)
if opt["role"] == "q":
    c = mt.connect(db)
    cursors = [c.cursor() for _ in QUERIES]
    for line in sys.stdin:
        req = json.loads(line)
        try:
            c.begin(tpb=mt.snapshot_tpb(req["n"]))
            res = run_queries(cursors, req["blk"], tuple(req["range"]))
            c.commit()
            print(json.dumps({"ok": True, "res": res}), flush=True)
        except Exception as exc:     # noqa: BLE001
            try:
                c.rollback()
            except Exception:        # noqa: BLE001
                pass
            print(json.dumps({"ok": False, "error": str(exc)}), flush=True)
    c.close()
    sys.exit(0)

# ------------------------------------------------------------------ process P
rep = mt.Report("MT-03", opt)
if opt["create"]:
    mt.create_db(db, opt["page_size"])
con = mt.connect(db)
cur = con.cursor()
if opt["create"]:
    cur.execute("create table acc (id bigint not null, blk integer not null, amount bigint, ver integer, "
                "pad varchar(200), constraint acc_pk primary key (id))")
    cur.execute("create index acc_blk on acc (blk)")
    cur.execute("create table hot (blk integer not null, constraint hot_pk primary key (blk))")
    con.commit()
    cur.execute("""execute block as declare i integer = 0;
    begin
      while (i < %d) do
      begin
        insert into acc (id, blk, amount, ver, pad)
          values (:i, :i / %d, 1000, 0, lpad('', 150 + mod(:i, 40), uuid_to_char(gen_uuid())));
        i = i + 1;
      end
    end""" % (opt["rows"], BLK))
    for b in HOT:
        cur.execute("insert into hot values (?)", (b,))
    con.commit()
stats0 = mt.page_copy_stats(cur)
con.commit()
ROWS = opt["rows"]
NBLK = ROWS // BLK
STOP = mt.stop_time(opt["seconds"])


def writer(seed):
    rnd = random.Random(seed)
    c = mt.connect(db)
    c.main_transaction.default_tpb = mt.tpb("RCC")
    k = c.cursor()
    while time.time() < STOP:
        try:
            blk = rnd.choice(HOT) if rnd.random() < 0.5 else rnd.randrange(NBLK)
            a = blk * BLK + rnd.randrange(BLK)
            if rnd.random() < 0.7:
                b = blk * BLK + rnd.randrange(BLK)
                d = rnd.randint(1, 50)
                k.execute("update acc set amount = amount - ?, ver = ver + 1 where id = ?", (d, a))
                k.execute("update acc set amount = amount + ?, ver = ver + 1 where id = ?", (d, b))
            else:
                k.execute("select blk, amount, ver, pad from acc where id = ? with lock", (a,))
                row = k.fetchone()
                k.execute("delete from acc where id = ?", (a,))
                k.execute("insert into acc (id, blk, amount, ver, pad) values (?, ?, ?, ?, ?)",
                          (a, row[0], row[1], row[2] + 1, row[3]))
                rep.count("writer_move")
            if rnd.random() < 0.1:
                c.rollback()
            else:
                c.commit()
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


def reader(seed):
    rnd = random.Random(seed)
    env = dict(os.environ)
    env["FB_PAGE_COPY"] = "0"
    env.pop("FB_PAGE_COPY_BREAK", None)
    q = subprocess.Popen([sys.executable, "-u", os.path.abspath(__file__), root, db, "role=q"], env=env,
                         stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
    c = mt.connect(db)
    c.main_transaction.default_tpb = mt.tpb("SN")
    cursors = [c.cursor() for _ in QUERIES]
    ks = c.cursor()
    blk = rnd.choice(HOT)
    while time.time() < STOP:
        if rnd.random() < 0.3:
            blk = rnd.choice(HOT)
        lo = blk * BLK - 40
        rng = (lo, lo + 80)
        c.begin()
        ks.execute("select rdb$get_context('SYSTEM', 'SNAPSHOT_NUMBER') from rdb$database")
        n = int(ks.fetchone()[0])
        rounds = []
        for _ in range(2):           # the second round reuses the copies of the first one
            rounds.append(run_queries(cursors, blk, rng))
        q.stdin.write(json.dumps({"n": n, "blk": blk, "range": rng}) + "\n")
        q.stdin.flush()
        answer = json.loads(q.stdout.readline())
        c.commit()
        if not answer["ok"]:
            rep.violation("Q error", answer["error"])
            continue
        for res in rounds:
            for (name, mine), (_, ref) in zip(res, answer["res"]):
                if mine != ref:
                    rep.violation("O3 " + name, (n, blk, mine, ref))
        rep.count("o3_checks")
    q.stdin.close()
    q.wait(timeout=60)
    c.close()


targets = [(mt.guarded(rep, "writer")(writer), (opt["seed"] * 1000 + i,)) for i in range(opt["writers"])]
targets += [(mt.guarded(rep, "reader")(reader), (opt["seed"] * 1000 + 100 + i,)) for i in range(opt["readers"])]
mt.run_threads(targets)
delta = mt.stats_delta(mt.page_copy_stats(cur), stats0)
con.commit()
con.close()
rep.info["stats"] = delta
extra_ok = True
if mt.page_copy_on() and delta is not None and (delta["copies"] == 0 or delta["taken"] == 0):
    rep.info["no_copies"] = True
    extra_ok = False
rep.finish(require={"writer_commit": 1, "writer_move": 1, "o3_checks": 1}, extra_ok=extra_ok)
