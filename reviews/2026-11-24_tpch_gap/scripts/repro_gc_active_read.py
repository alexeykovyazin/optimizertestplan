"""repro_gc_active_read.py - a reader gets the data of a rolled back record version (short test).

Usage: python repro_gc_active_read.py <firebird root> <new database file>
              [seconds=60] [rows=128] [writers=2] [readers=16] [loops=200] [gc=1] [maxwrong=20]
              [mode=dead|savepoint] [hold=0.02] [pad=150]

The script uses embedded access. The server mode comes from firebird.conf of <firebird root>
(ServerMode = Super). It needs firebird-driver 2.0.x (pip install firebird-driver).

Table T: <rows> records, AMOUNT = 1000. No committed transaction changes AMOUNT.
  - Each writer has its own range of ID. It repeats two transactions:
      1. NO_AUTO_UNDO: update t set amount = amount + 1, ver = ver + 1 where id between ? and ?; ROLLBACK.
         The rollback leaves a dead record version for each record.
      2. update t set ver = ver + 1 where id between ? and ?; COMMIT.
         For each record, this transaction backs out the dead version and then makes a new version.
  - Each reader (SNAPSHOT) repeats <loops> times in one EXECUTE BLOCK:
      select id, amount, ver, rdb$record_version from t where amount <> 1000
    The result must be empty.
  - gc=0: the readers attach with isc_dpb_no_garbage_collect (as gbak does). Then only the writers
    back out the dead versions. The default is gc=1 (usual attachments).

  - mode=savepoint: no dead versions. Each writer repeats one SNAPSHOT transaction:
      SAVEPOINT S1; update t set amount = amount + 1, ver = ver + 1 ...; ROLLBACK TO SAVEPOINT S1;
      update t set ver = ver + 1 ...; COMMIT after <hold> seconds.
    Use it with a small number of CPU, for example:
      taskset -c 0,1 python repro_gc_active_read.py <root> <db> mode=savepoint rows=1 writers=1 readers=4 loops=2000
  - pad=N: the length of the PAD column. pad=20000 makes each record longer than a page (records with fragments),
    for example: pad=20000 rows=16 loops=50

Output: a line "WRONG {json}" for each wrong record and "RESULT {json}" at the end.
Exit code 1 if a wrong record was found."""
import json
import os
import subprocess
import sys
import threading
import time

root, db = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2])
opt = {"seconds": 60.0, "rows": 128, "writers": 2, "readers": 16, "loops": 200, "gc": 1, "maxwrong": 20, "mode": "dead", "hold": 0.02, "pad": 150}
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
SN = fd.tpb(fd.Isolation.SNAPSHOT)
NO_UNDO = fd.TPB(isolation=fd.Isolation.SNAPSHOT, no_auto_undo=True).get_buffer()
Q_READ = """execute block returns (id integer, amount integer, ver integer, rv bigint, tra bigint) as
declare i integer = 0;
begin
  while (i < %d) do
  begin
    for select id, amount, ver, rdb$record_version from t where amount <> 1000
        into :id, :amount, :ver, :rv do
    begin
      tra = current_transaction;
      suspend;
    end
    i = i + 1;
  end
end""" % opt["loops"]

lock = threading.Lock()
counts = {"cycles": 0, "scans": 0}
wrong = []
errors = []
start = time.time()
stop = start + opt["seconds"]


def done():
    return time.time() >= stop or len(wrong) >= opt["maxwrong"]


def setup():
    if os.path.exists(db):
        os.remove(db)
    isql = os.path.join(root, "isql.exe") if os.name == "nt" else os.path.join(root, "bin", "isql")
    subprocess.run([isql, "-q", "-user", USER], text=True, check=True, stdout=subprocess.DEVNULL,
                   input="create database '%s' page_size 8192;\n" % db)
    with fd.connect_server("", user=USER) as srv:     # embedded service: forced writes off, no auto sweep
        srv.database.set_write_mode(database=db, mode=fd.DbWriteMode.ASYNC)
        srv.database.set_sweep_interval(database=db, interval=0)
    with fd.connect(db, user=USER) as con:
        cur = con.cursor()
        cur.execute("create table t (id integer not null primary key, amount integer, ver integer, "
                    "pad varchar(%d))" % max(200, opt["pad"]))
        con.commit()
        cur.execute("""execute block as declare i integer = 0;
        begin
          while (i < %d) do
          begin
            insert into t values (:i, 1000, 0, lpad('', %d, uuid_to_char(gen_uuid())));
            i = i + 1;
          end
        end""" % (opt["rows"], opt["pad"]))
        con.commit()


def writer(n):
    lo = n * opt["rows"] // opt["writers"]
    hi = (n + 1) * opt["rows"] // opt["writers"] - 1
    try:
        with fd.connect(db, user=USER) as c:
            k = c.cursor()
            while not done() and opt["mode"] == "savepoint":
                c.begin(tpb=SN)
                c.savepoint("S1")
                k.execute("update t set amount = amount + 1, ver = ver + 1 where id between ? and ?", (lo, hi))
                c.rollback(savepoint="S1")
                k.execute("update t set ver = ver + 1 where id between ? and ?", (lo, hi))
                time.sleep(opt["hold"])
                c.commit()
                with lock:
                    counts["cycles"] += 1
            while not done():
                c.begin(tpb=NO_UNDO)
                k.execute("update t set amount = amount + 1, ver = ver + 1 where id between ? and ?", (lo, hi))
                c.rollback()
                c.begin(tpb=SN)
                k.execute("update t set ver = ver + 1 where id between ? and ?", (lo, hi))
                c.commit()
                with lock:
                    counts["cycles"] += 1
    except Exception as exc:     # noqa: BLE001
        with lock:
            errors.append("writer: " + " | ".join(str(exc).splitlines())[:300])


def reader(n):
    try:
        with fd.connect(db, user=USER, no_gc=not opt["gc"]) as c:
            k = c.cursor()
            while not done():
                c.begin(tpb=SN)
                k.execute(Q_READ)
                rows = k.fetchall()
                c.commit()
                with lock:
                    counts["scans"] += opt["loops"]
                    for row in rows:
                        item = {"t": round(time.time() - start, 2), "reader": n, "reader_transaction": row[4],
                                "id": row[0], "amount": row[1], "ver": row[2], "rdb$record_version": row[3]}
                        wrong.append(item)
                        print("WRONG", json.dumps(item), flush=True)
    except Exception as exc:     # noqa: BLE001
        with lock:
            errors.append("reader: " + " | ".join(str(exc).splitlines())[:300])


setup()
with fd.connect(db, user=USER) as con:
    print("server:", con.info.version, "| firebird.conf:",
          [line.strip() for line in open(os.path.join(root, "firebird.conf")) if line.strip()
           and not line.lstrip().startswith("#")], flush=True)
threads = [threading.Thread(target=writer, args=(i,)) for i in range(opt["writers"])]
threads += [threading.Thread(target=reader, args=(i,)) for i in range(opt["readers"])]
for t in threads:
    t.start()
for t in threads:
    t.join()
with fd.connect(db, user=USER) as con:
    cur = con.cursor()
    cur.execute("select count(*) from t where amount <> 1000")
    final = cur.fetchone()[0]
print("RESULT " + json.dumps({"args": opt, "counts": counts, "wrong_records": len(wrong),
                              "seconds_to_first_wrong": wrong[0]["t"] if wrong else None,
                              "seconds": round(time.time() - start, 1), "errors": errors[:5],
                              "final_wrong_records": final}), flush=True)
sys.exit(1 if wrong or errors else 0)
