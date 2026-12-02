import json, sys, os, re
def walk(n, d, out):
    t = n["Node Type"]
    extra = []
    for k in ("Join Type", "Relation Name", "Alias", "Index Name", "Subplan Name", "Parent Relationship", "CTE Name", "Strategy"):
        if k in n and not (k == "Parent Relationship" and n[k] in ("Outer", "Inner")): extra.append("%s" % n[k])
    cond = [("%s: %s" % (k.replace(" Cond", "").replace("Index", "idx"), n[k][:90])) for k in ("Hash Cond", "Index Cond", "Join Filter", "Filter", "Merge Cond") if k in n]
    rem = n.get("Rows Removed by Filter"); 
    out.append("%s%s [%s] est=%s act=%s x%s%s %s" % ("  " * d, t, " ".join(extra), n.get("Plan Rows"), n.get("Actual Rows"), n.get("Actual Loops"), (" removed=%s" % rem) if rem else "", " | ".join(cond)))
    for c in n.get("Plans", []): walk(c, d + 1, out)
for f in sorted(os.listdir("pg")):
    if not f.endswith(".json"): continue
    text = open(os.path.join("pg", f), encoding="utf-8", errors="replace").read()
    text = "\n".join(l for l in text.splitlines() if not l.startswith("Time:"))
    try:
        j = json.loads(text)
    except Exception as e:
        open(os.path.join("pg", f[:-5] + ".txt"), "w").write("PARSE ERROR %r\n%s" % (e, text[:300])); continue
    out = []
    walk(j[0]["Plan"], 0, out)
    out.append("Execution Time: %.1f ms, Planning %.1f ms" % (j[0].get("Execution Time", 0), j[0].get("Planning Time", 0)))
    open(os.path.join("pg", f[:-5] + ".txt"), "w", encoding="utf-8").write("\n".join(out) + "\n")
