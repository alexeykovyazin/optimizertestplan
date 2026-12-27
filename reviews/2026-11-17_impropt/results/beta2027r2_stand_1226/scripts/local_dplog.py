"""dplog.py <arm> <out>: prepares the full list, the engine writes the prices of the greedy and the DP order."""
import json, os, sys
from b27x import *
L = [x for x in json.load(open(os.environ.get("DPLIST","list_full.json")))]; L.sort(key=lambda x: DB[x[0]])
log = os.path.join(BASE, "out", sys.argv[2] + ".log"); open(log, "w").close(); os.environ["FB_DP_LOG"] = log
srv = Server(sys.argv[1]).start(); con = None; cur_db = None
with open("out/" + sys.argv[2] + ".jsonl", "w", encoding="utf-8") as f:
    for s, q, _ in L:
        if DB[s] != cur_db:
            if con: con.close()
            con = srv.connect(DB[s]); cur_db = DB[s]
        open(log, "a").write("Q %s %s\n" % (s, q)); cur = con.cursor(); st = cur.prepare(sql_of(s, q))
        f.write(json.dumps(dict(suite=s, q=q, dplan=st.detailed_plan)) + "\n"); st.free(); cur.close()
con.close(); srv.stop(); print("ok", len(L)); os._exit(0)
