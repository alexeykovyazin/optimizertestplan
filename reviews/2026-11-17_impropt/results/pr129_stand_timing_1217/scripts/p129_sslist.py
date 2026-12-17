"""p129_sslist.py <plans base> <plans new> <out list>: the SQLStorm queries whose plan differs between the two
builds, the query 9660.sql and 300 control queries (fixed random sample of the queries with a plan)."""
import json, random, sys
def load(p):
    return {r["query"]: (r.get("plan") if r.get("ok") else "ERR " + r.get("error", "")) for r in map(json.loads, open(p, encoding="utf-8"))}
a, b = load(sys.argv[1]), load(sys.argv[2])
changed = sorted((q for q in a if a[q] != b.get(q)), key=lambda n: int(n.split(".")[0]))
ok = sorted((q for q in a if q not in changed and not a[q].startswith("ERR ")), key=lambda n: int(n.split(".")[0]))
ctl = sorted(random.Random(129).sample(ok, 300), key=lambda n: int(n.split(".")[0]))
names = changed + [q for q in ["9660.sql"] if q not in changed] + [q for q in ctl if q != "9660.sql"]
open(sys.argv[3], "w").write("\n".join(names) + "\n")
print("plans", len(a), len(b), "changed", len(changed), changed[:40], "list", len(names))
