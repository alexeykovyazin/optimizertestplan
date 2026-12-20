"""repro_hqbird_gc_bugs.py - standalone repro of two engine bugs found by the page copy MT tests (2026-12-20).

Usage: python repro_hqbird_gc_bugs.py <firebird root> <new database file> [seconds=900] [big=1] [readers=8]

The script uses embedded access: the server mode comes from firebird.conf of <firebird root>
(ServerMode = Super / SuperClassic / Classic). It needs firebird-driver 2.0.x (pip install firebird-driver).

Table ACC: 100 000 records in 6 250 blocks of 16 records (column BLK), AMOUNT = 1000 at the start.
The workload never changes the sum of AMOUNT of a block in a committed state:
  - writers (4, READ COMMITTED READ CONSISTENCY): move an amount between two records of one block;
    increment VER of 251 blocks; 40 % of the transactions roll back;
  - big=1: 5 % of the writer transactions are big: NO_AUTO_UNDO, UPDATE ... SET VER = VER + 1,
    AMOUNT = AMOUNT + 1 for 1 251 blocks (about 20 000 records), then ROLLBACK;
  - one connection holds a SNAPSHOT transaction for 8 s, then commits (repeats);
  - readers (SNAPSHOT and READ COMMITTED READ CONSISTENCY, one after the other) run in each transaction
      select blk, sum(amount), count(*), list(id:amount:ver:rdb$record_version) from acc
      group by blk having sum(amount) <> 16000 or count(*) <> 16
    (full scan, and the same with PLAN (ACC INDEX (ACC_PK))). The result must be empty.

Bug A (Super): the reader query returns a block. A record of the block has the AMOUNT of a rolled back
(invisible) version and the RDB$RECORD_VERSION of the committed version. Run with big=1.
Bug B (Classic, SuperClassic): writers get "page N, page type 4 lock denied" / "lock conversion denied";
sometimes the process ends with "terminate called after throwing an instance of 'Firebird::status_exception'"
(SIGABRT). Run with big=0 hot=1 (hot=1: each reader transaction also reads 5 hot blocks by index ACC_BLK).

Output: lines "WRONG ..." for each wrong block, "WRITER ERROR ..." for unexpected writer errors, and
"RESULT {json}" at the end. Exit code 1 if a wrong block or an unexpected error was found."""
import json
import os
import random
import subprocess
import sys
import threading
import time

root, db = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2])
opt = {"seconds": 900.0, "big": 1, "readers": 8, "writers": 4, "hot": 0}
for a in sys.argv[3:]:
    k, v = a.split("=", 1)
    opt[k] = type(opt[k])(v)

os.environ["FIREBIRD"] = root
if os.name == "nt":
    os.environ["PATH"] = root + os.pathsep + os.environ["PATH"]
    LIB = os.path.join(root, "fbclient.dll")
else:
    LIB = os.path.join(root, "lib", "libfbclient.so")
    os.environ["LD_LIBRARY_PATH"] = os.path.join(root, "lib") + os.pathsep + os.environ.get("LD_LIBRARY_PATH", "")
import firebird.driver as fd   # noqa: E402

fd.driver_config.fb_client_library.value = LIB
USER = "SYSDBA"
ROWS, BLK = 100000, 16
NBLK = ROWS // BLK
HOT = list(range(100, 132))
RCC = fd.tpb(fd.Isolation.READ_COMMITTED_READ_CONSISTENCY)
SN = fd.tpb(fd.Isolation.SNAPSHOT)
BIG = fd.TPB(isolation=fd.Isolation.READ_COMMITTED_READ_CONSISTENCY, no_auto_undo=True).get_buffer()
EXPECTED = ("deadlock", "update conflict", "lock conflict", "concurrent transaction", "lock time-out")
GRP = ("select blk, sum(amount), count(*), "
       "list(id || ':' || amount || ':' || ver || ':' || rdb$record_version, ' ') from acc %s "
       "group by blk having sum(amount) <> %d or count(*) <> %d %s")
Q_FULL = GRP % ("", BLK * 1000, BLK, "")
Q_INDEX = GRP % ("where id >= 0", BLK * 1000, BLK, "plan (acc index (acc_pk))")

lock = threading.Lock()
counts = {}
wrong = []
errors = []
stop = time.time() + opt["seconds"]


def count(name, n=1):
    with lock:
        counts[name] = counts.get(name, 0) + n


def connect():
    return fd.connect(db, user=USER, charset="UTF8")


def setup():
    if os.path.exists(db):
        os.remove(db)
    isql = os.path.join(root, "isql.exe") if os.name == "nt" else os.path.join(root, "bin", "isql")
    subprocess.run([isql, "-q", "-user", USER], text=True, check=True, stdout=subprocess.DEVNULL,
                   input="create database '%s' page_size 8192 default character set utf8;\n" % db)
    with fd.connect_server("", user=USER) as srv:     # embedded service: forced writes off
        srv.database.set_write_mode(database=db, mode=fd.DbWriteMode.ASYNC)
    con = connect()
    cur = con.cursor()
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
    con.close()


def writer(seed):
    rnd = random.Random(seed)
    c = connect()
    c.main_transaction.default_tpb = RCC
    k = c.cursor()
    while time.time() < stop:
        try:
            r = rnd.random()
            if opt["big"] and r < 0.05:
                c.begin(tpb=BIG)
                lo = rnd.randrange(NBLK - 1300)
                k.execute("update acc set ver = ver + 1, amount = amount + 1 where blk between ? and ?",
                          (lo, lo + 1250))
                time.sleep(rnd.random())
                c.rollback()
                count("big_rollback")
                continue
            if r < 0.15:
                lo = rnd.randrange(NBLK - 300)
                k.execute("update acc set ver = ver + 1 where blk between ? and ?", (lo, lo + 250))
                count("mass_update")
            else:
                blk = rnd.choice(HOT) if rnd.random() < 0.5 else rnd.randrange(NBLK)
                a, b = blk * BLK + rnd.randrange(BLK), blk * BLK + rnd.randrange(BLK)
                d = rnd.randint(1, 50)
                k.execute("update acc set amount = amount - ?, ver = ver + 1 where id = ?", (d, a))
                k.execute("update acc set amount = amount + ?, ver = ver + 1 where id = ?", (d, b))
                count("move")
            if rnd.random() < 0.4:
                c.rollback()
                count("rollback")
            else:
                c.commit()
                count("commit")
        except Exception as exc:     # noqa: BLE001
            text = " | ".join(str(exc).splitlines())
            if not any(s in text.lower() for s in EXPECTED):
                with lock:
                    errors.append(text[:300])
                print("WRITER ERROR", text[:300], flush=True)
            count("writer_errors")
            try:
                c.rollback()
            except Exception:        # noqa: BLE001
                pass
    c.close()


def old_snapshot():
    c = connect()
    k = c.cursor()
    while time.time() < stop - 3:
        c.begin(tpb=SN)
        k.execute("select count(*) from rdb$database")
        k.fetchone()
        time.sleep(8)
        c.commit()
        time.sleep(1)
    c.close()


def reader(n):
    iso = "SN" if n % 2 == 0 else "RCC"
    c = connect()
    c.main_transaction.default_tpb = SN if iso == "SN" else RCC
    k = c.cursor()
    rnd = random.Random(1000 + n)
    while time.time() < stop:
        try:
            for _ in range(5 if opt["hot"] else 0):     # hot=1: also read hot blocks by index ACC_BLK
                k.execute("select count(*), sum(amount) from acc where blk = ? plan (acc index (acc_blk))",
                          (rnd.choice(HOT),))
                k.fetchone()
            for name, q in (("full", Q_FULL), ("index", Q_INDEX)):
                k.execute(q)
                rows = k.fetchall()
                count("reads")
                for row in rows:
                    k2 = c.cursor()
                    k2.execute("select current_transaction, rdb$get_context('SYSTEM', 'SNAPSHOT_NUMBER') "
                               "from rdb$database")
                    me, snap = k2.fetchone()
                    k2.close()
                    item = {"t": round(opt["seconds"] - (stop - time.time()), 1), "isolation": iso, "scan": name,
                            "reader_transaction": me, "snapshot": snap, "blk": row[0], "sum": int(row[1]),
                            "count": row[2], "records id:amount:ver:rdb$record_version": str(row[3])}
                    with lock:
                        wrong.append(item)
                    print("WRONG", json.dumps(item), flush=True)
            c.commit()
        except Exception as exc:     # noqa: BLE001
            with lock:
                errors.append("reader: " + " | ".join(str(exc).splitlines())[:300])
            try:
                c.rollback()
            except Exception:        # noqa: BLE001
                pass
    c.close()


setup()
with fd.connect(db, user=USER) as con:
    print("server:", con.info.version, "| firebird.conf:",
          [line.strip() for line in open(os.path.join(root, "firebird.conf")) if line.strip()
           and not line.lstrip().startswith("#")], flush=True)
threads = [threading.Thread(target=writer, args=(i,)) for i in range(opt["writers"])]
threads += [threading.Thread(target=reader, args=(i,)) for i in range(opt["readers"])]
threads.append(threading.Thread(target=old_snapshot))
for t in threads:
    t.start()
for t in threads:
    t.join()
with connect() as con:
    cur = con.cursor()
    cur.execute(Q_FULL)
    final = cur.fetchall()
print("RESULT " + json.dumps({"args": opt, "counts": counts, "wrong_blocks": len(wrong),
                              "unexpected_errors": len(errors), "final_wrong_blocks": len(final),
                              "first_errors": errors[:5]}), flush=True)
sys.exit(1 if wrong or errors else 0)
