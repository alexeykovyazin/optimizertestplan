"""repro_backout_visible.py <root> <db file> <variant> [seconds=60] [writers=4] [readers=8] [rows=100000]
Repro of MT-09 finding: readers see SUM(amount) + 1 while big transactions that add 1 are rolled back.

Variants (what ends the big transaction UPDATE ACC SET amount = amount + 1 over 20 000 records):
  rb_noundo    explicit ROLLBACK, TPB no_auto_undo
  rb_undo      explicit ROLLBACK, normal TPB (undo log)
  kill_noundo  the connection is dropped (DELETE FROM MON$ATTACHMENTS) during the UPDATE or after it
  kill_undo    the same with a normal TPB
Readers (SNAPSHOT and READ COMMITTED READ CONSISTENCY) check SUM(amount) = rows * 1000. On a wrong sum the
reader reads, in the same transaction, the records with amount <> 1000 and their RDB$RECORD_VERSION (the
transaction that wrote the visible version). Writers log the number of every big transaction and how it ended.
Output: one JSON line "RESULT {...}"."""
import json
import random
import sys
import threading
import time

sys.path.insert(0, __import__("os").path.dirname(__import__("os").path.abspath(__file__)))
import pagecopy_mt_common as mt   # noqa: E402

root, db, variant = sys.argv[1], sys.argv[2], sys.argv[3]
opt = {"seconds": 60.0, "writers": 4, "readers": 8, "rows": 100000}
for a in sys.argv[4:]:
    k, v = a.split("=")
    opt[k] = type(opt[k])(v)
mt.init(root)
D = mt.DRV
mt.create_db(db)
con = mt.connect(db)
cur = con.cursor()
cur.execute("create table acc (id integer not null primary key, amount bigint, pad varchar(100))")
con.commit()
cur.execute("""execute block as declare i integer = 0;
begin while (i < %d) do begin insert into acc values (:i, 1000, lpad('', 60, 'p')); i = i + 1; end end"""
            % opt["rows"])
con.commit()
TOTAL = 1000 * opt["rows"]
STOP = time.time() + opt["seconds"]
lock = threading.Lock()
big = {}                 # transaction number -> how it ended
atts = {}                # writer number -> attachment id
seen = []                # wrong sums with the transactions of the visible versions
counts = {"reads": 0, "wrong": 0, "big": 0, "kills": 0, "killed": 0}
NOUNDO = variant.endswith("noundo")
KILL = variant.startswith("kill")


def tpb():
    return D.TPB(isolation=D.Isolation.READ_COMMITTED_READ_CONSISTENCY, no_auto_undo=NOUNDO).get_buffer()


def writer(n):
    rnd = random.Random(n)
    c = None
    while time.time() < STOP:
        try:
            if c is None:
                c = mt.connect(db)
                k = c.cursor()
                k.execute("select current_connection from rdb$database")
                with lock:
                    atts[n] = k.fetchone()[0]
                c.commit()
            c.begin(tpb=tpb())
            k.execute("select current_transaction from rdb$database")
            tra = k.fetchone()[0]
            with lock:
                big[tra] = "running"
                counts["big"] += 1
            lo = rnd.randrange(opt["rows"] - 20000)
            k.execute("update acc set amount = amount + 1 where id between ? and ?", (lo, lo + 19999))
            with lock:
                big[tra] = "updated"
            time.sleep(rnd.uniform(0, 1.5 if KILL else 0.5))
            c.rollback()
            with lock:
                big[tra] = "rolled back"
        except Exception as exc:     # noqa: BLE001
            with lock:
                big[tra] = "killed while " + big.get(tra, "?") + ": " + str(exc).splitlines()[0][:60]
                counts["killed"] += 1
            try:
                c.close()
            except Exception:        # noqa: BLE001
                pass
            c = None
    if c is not None:
        c.close()


def killer():
    rnd = random.Random(7)
    c = mt.connect(db)
    k = c.cursor()
    while time.time() < STOP - 1:
        time.sleep(rnd.uniform(0.2, 0.8))
        with lock:
            ids = list(atts.values())
        if not ids:
            continue
        try:
            k.execute("delete from mon$attachments where mon$attachment_id = ?", (rnd.choice(ids),))
            c.commit()
            counts["kills"] += 1
        except Exception:            # noqa: BLE001
            c.rollback()
    c.close()


def reader(n):
    iso = "SN" if n % 2 == 0 else "RCC"
    c = mt.connect(db)
    c.main_transaction.default_tpb = mt.tpb(iso)
    k, k2 = c.cursor(), c.cursor()
    while time.time() < STOP:
        k.execute("select count(*), sum(amount) from acc")
        cnt, s = k.fetchone()
        with lock:
            counts["reads"] += 1
        if s != TOTAL:
            k2.execute("select id, amount, rdb$record_version from acc where amount <> 1000 rows 5")
            rows = [tuple(int(x) for x in r) for r in k2.fetchall()]
            k2.execute("select current_transaction from rdb$database")
            me = k2.fetchone()[0]
            with lock:
                counts["wrong"] += 1
                seen.append({"t": round(time.time() - STOP + opt["seconds"], 1), "iso": iso, "sum": int(s) - TOTAL,
                             "reader_tra": me, "rows": rows})
        c.commit()
    c.close()


ts = [threading.Thread(target=writer, args=(i,)) for i in range(opt["writers"])]
ts += [threading.Thread(target=reader, args=(i,)) for i in range(opt["readers"])]
if KILL:
    ts.append(threading.Thread(target=killer))
for t in ts:
    t.start()
for t in ts:
    t.join()
cur.execute("select sum(amount) from acc")
final = int(cur.fetchone()[0]) - TOTAL
con.commit()
con.close()
for s in seen:                       # how did the transactions of the visible versions end
    s["writers"] = {r[2]: big.get(r[2], "not a big transaction") for r in s["rows"]}
print("RESULT " + json.dumps({"variant": variant, "counts": counts, "final_delta": final, "wrong": seen[:20]}))
