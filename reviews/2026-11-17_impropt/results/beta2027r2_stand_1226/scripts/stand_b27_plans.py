"""b27_plans.py <arm> <group>: prepares every query of the suites of the group, writes the plans to out/plans_<arm>_<group>.jsonl."""
import json, os, sys, time
from b27 import *
arm, group = sys.argv[1], sys.argv[2]
G = {"cat": [s for s, _, _ in SUITES if s != "sqlstorm"], "ss": ["sqlstorm"]}[group]
srv = Server(arm).start()
with open(os.path.join(BASE, "out", "plans_%s_%s.jsonl" % (arm, group)), "w", encoding="utf-8") as f:
    con = None; cur_db = None
    for s in G:
        t = time.time(); n = ok = 0
        if DB[s] != cur_db:
            if con: con.close()
            con = srv.connect(DB[s]); cur_db = DB[s]
            c = con.cursor(); c.execute("select rdb$get_context('SYSTEM','ENGINE_VERSION') from rdb$database"); v = c.fetchone()[0]
            c.execute("select trim(r.rdb$relation_name) from rdb$relations r where r.rdb$relation_name starting with 'STAT$'")
            st = [r[0] for r in c.fetchall()]; cnt = {}
            for r in st:
                c.execute('select count(*) from "%s"' % r); cnt[r] = c.fetchone()[0]
            print(arm, cur_db, v, cnt, flush=True); c.close(); con.commit()
        for q in names(s):
            sql = sql_of(s, q); cur = con.cursor(); n += 1; t0 = time.perf_counter()
            try:
                st = cur.prepare(sql); ms = (time.perf_counter() - t0) * 1000
                rec = dict(suite=s, q=q, ms=round(ms, 2), plan=st.plan, dplan=st.detailed_plan); st.free(); ok += 1
            except Exception as e:
                rec = dict(suite=s, q=q, ms=round((time.perf_counter() - t0) * 1000, 2), error=str(e)[:300])
            cur.close(); f.write(json.dumps(rec) + "\n")
            if not srv.alive(): print("SERVER ENDED at", s, q, flush=True); f.flush(); os._exit(3)
            if n % 1000 == 0: f.flush()
        print(arm, s, "queries", n, "ok", ok, "%.0f s" % (time.time() - t), flush=True)
con.close(); srv.stop(); print("PLANSDONE", arm, group, flush=True); os._exit(0)
