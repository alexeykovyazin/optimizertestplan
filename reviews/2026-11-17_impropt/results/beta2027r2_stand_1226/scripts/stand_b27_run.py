"""b27_run.py <list.json> <tag> <arm> <round> <timeout s> [suite ...]: runs the queries of the list on one arm.
Per query: prepare, 1 warm-up run, 1 measured run; statistics from a fbtracemgr session, its raw text goes to trace/."""
import csv, decimal, hashlib, json, os, sys, time
from b27 import *
import fbtrace_b27
lst, tag, arm, rnd, tmo = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4], int(sys.argv[5])
only = set(sys.argv[6:])
items = json.load(open(lst))                      # [[suite, query, warm-up 0/1], ...]
if only: items = [x for x in items if x[0] in only]
F = ["suite", "q", "arm", "round", "status", "ms", "warm_ms", "prep_ms", "rows", "sum", "sum9", "trace_ms", "reads", "fetches",
     "writes", "marks", "rec_seq", "rec_idx", "warm_fetches", "warm_reads", "tstats", "error"]
def norm(v): return "%.9g" % v if isinstance(v, float) else repr(v)
def sums(rows):
    h = lambda x: hashlib.md5("\x1e".join(sorted(x)).encode()).hexdigest()[:12]
    return h([repr(tuple(r)) for r in rows]), h(["|".join(norm(v) for v in r) for r in rows])
srv = Server(arm).start()
out = open(os.path.join(BASE, "out", "%s_%s_r%s.csv" % (tag, arm, rnd)), "a", newline="", encoding="utf-8")
w = csv.DictWriter(out, F)
if out.tell() == 0: w.writeheader()
donefile = os.path.join(BASE, "out", "%s_%s_r%s.done" % (tag, arm, rnd))   # a restart after a server end goes on from here
done = {tuple(l.rstrip("\n").split("|")) for l in open(donefile)} if os.path.exists(donefile) else set()
items = [x for x in items if (x[0], x[1]) not in done]
df = open(donefile, "a")
squash = lambda x: " ".join(x.split())
KEYS = ("reads", "fetches", "writes", "marks", "rec_seq", "rec_idx", "tstats")
def finish(rows, pend, tr, att, wait):
    """gives the trace records to the runs (same order, same start of the text) and writes the rows"""
    end = time.time() + wait
    while time.time() < end and len(tr.recs[att]) < len(pend):
        time.sleep(0.5)
        with tr.lock:
            if tr.block and time.time() - tr.last > 2: tr._flush()
    recs = list(tr.recs[att]); i = miss = 0
    for r, head in pend:
        while i < len(recs) and not recs[i]["sql"].startswith(head) and any(x in recs[i]["sql"].upper() for x in ("SET STATEMENT", "RDB$SET_CONTEXT")): i += 1
        if i < len(recs) and recs[i]["sql"].startswith(head):
            r.update({k: recs[i][k] for k in KEYS}); r["trace_ms"] = recs[i]["ms"]; i += 1
        else: miss += 1
    for row, a, b in rows:
        if b is not None: row.update(warm_fetches=a.get("fetches"), warm_reads=a.get("reads")); a = b
        row.update({k: v for k, v in a.items()}); w.writerow({k: row.get(k) for k in F})
    out.flush(); print("trace records", len(recs), "runs", len(pend), "without a record", miss, flush=True)
dbs = []
for s, q, _ in items:
    if DB[s] not in dbs: dbs.append(DB[s])
def reset(con):
    con.execute_immediate("SET STATEMENT TIMEOUT %d SECOND" % tmo)
for db in dbs:
    t0 = time.time()
    con = srv.connect(db); reset(con)
    tr = fbtrace_b27.TraceStat(os.path.join(srv.root, "fbtracemgr.exe"), "localhost/%d:service_mgr" % srv.port, db,
                               os.path.join(BASE, "out"), user=fbenv.FB_USER, password=fbenv.FB_PASSWORD, name="b27_%s" % arm)
    tr.raw = open(os.path.join(BASE, "trace", "%s_%s_r%s_%s.log" % (tag, arm, rnd, db)), "a", encoding="utf-8")
    tr.start(); att = con.info.id
    pend = []; rows_ = []
    def run(sql):
        cur = con.cursor(); t = time.perf_counter()
        try:
            cur.execute(sql); rows = cur.fetchall(); ms = (time.perf_counter() - t) * 1000
            r = dict(status="ok", ms=round(ms, 1), rows=len(rows)); r["sum"], r["sum9"] = sums(rows)
        except Exception as e:
            ms = (time.perf_counter() - t) * 1000; m = str(e).replace("\n", " ")
            r = dict(status="timeout" if "timeout" in m.lower() else "error", ms=round(ms, 1), error=m[:300])
        cur.close()
        if con.main_transaction.is_active(): con.commit()
        pend.append((r, squash(sql)[:150].strip())); return r
    for s, q, warm in items:
        if DB[s] != db: continue
        sql = sql_of(s, q); row = dict(suite=s, q=q, arm=arm, round=rnd); a = b = None
        try:
            cur = con.cursor(); t = time.perf_counter(); st = cur.prepare(sql); row["prep_ms"] = round((time.perf_counter() - t) * 1000, 1); st.free(); cur.close()
            a = run(sql)
            # a run of more than 15 s is not repeated: it is the measured run
            if warm and a["status"] == "ok" and a["ms"] < 15000:
                row.update(warm_ms=a["ms"]); b = run(sql)
        except Exception as e:
            a = dict(status="error", error=str(e)[:300]); b = None
        c = b or a; rows_.append((row, a, b)); df.write("%s|%s\n" % (s, q)); df.flush()
        print(arm, rnd, s, q, c.get("status"), row.get("warm_ms", ""), c.get("ms"), c.get("error", ""), flush=True)
        if not srv.alive():
            print("SERVER ENDED at", s, q, srv.proc.returncode, flush=True); finish(rows_, pend, tr, att, 1); os._exit(3)
    finish(rows_, pend, tr, att, 60)
    tr.stop(); tr.raw.close(); con.close(); print("DB", db, arm, rnd, "%.0f s" % (time.time() - t0), flush=True)
srv.stop(); print("RUNDONE", tag, arm, rnd, flush=True); os._exit(0)
