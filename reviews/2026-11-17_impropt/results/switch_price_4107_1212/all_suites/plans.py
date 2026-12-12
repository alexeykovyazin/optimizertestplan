"""plans.py <root> <alias> <out.jsonl> <dir> [<dir> ...] - the detailed plan of every .sql file of the folders
(prepare only, embedded access)."""
import json, os, sys, warnings
warnings.filterwarnings("ignore")
root, alias, out = sys.argv[1:4]
os.environ["FIREBIRD"] = root
from firebird.driver import connect, driver_config
driver_config.fb_client_library.value = os.path.join(root, "fbclient.dll")
con = connect(alias, user="SYSDBA", password="x", charset="UTF8")
n = ok = 0
with open(out, "w", encoding="utf-8") as fh:
    for d in sys.argv[4:]:
        suite = os.path.basename(d.rstrip("/\\"))
        for f in sorted(x for x in os.listdir(d) if x.lower().endswith(".sql")):
            sql = open(os.path.join(d, f), encoding="utf-8").read().strip().rstrip(";")
            rec = {"query": suite + "/" + f, "ok": False, "plan": None, "error": None}
            cur = con.cursor()
            try:
                st = cur.prepare(sql)
                rec["plan"] = st.detailed_plan
                rec["ok"] = True
                st.free()
            except Exception as e:
                rec["error"] = str(e)[:500]
            finally:
                cur.close()
            fh.write(json.dumps(rec, ensure_ascii=False) + "\n")
            n += 1; ok += rec["ok"]
print(n, "done,", ok, "with plan", flush=True)
con.close()
os._exit(0)
