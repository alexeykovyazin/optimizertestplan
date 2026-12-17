import csv, sys, statistics
csv.field_size_limit(10**9)
pg, rows = {}, {}
for r in csv.DictReader(open(sys.argv[1], encoding="utf-8")):
    if r["round"] == "0" or not r["ms"]:
        continue
    pg.setdefault((r["qid"], r["mode"]), []).append(float(r["ms"]) / 1000); rows[r["qid"]] = r["rows"]
old = {}
for r in csv.DictReader(open(sys.argv[2], encoding="utf-8")):
    if r["ms"]:
        old.setdefault((r["qid"], r["mode"]), []).append(float(r["ms"]) / 1000)
def fb(p):
    out = {}
    for r in csv.DictReader(open(p, encoding="utf-8", errors="replace")):
        if r["kind"] == "measured":
            out[r["qid"]] = (float(r["exec_ms"]) / 1000 if r["status"] == "ok" else None, r["status"], r["rows"])
    return out
A, B = fb(sys.argv[3]), fb(sys.argv[4])
med = lambda v: statistics.median(v) if v else None
print("| query | PG par | PG 1 proc | PG 1 proc 24.11 | FB r15d | FB PR 129 | PR129 / PG 1 proc | rows pg/fb |")
s = [0]*5; n = 0
for i in range(1, 23):
    q = "tpch_%02d" % i
    pp, ps, po = med(pg.get((q, "par"))), med(pg.get((q, "ser"))), med(old.get((q, "ser")))
    a, b = A.get(q, (None, "-", "")), B.get(q, (None, "-", ""))
    fmt = lambda x, st="": ("%.2f" % x) if x is not None else (st or "-")
    print("| %d | %s | %s | %s | %s | %s | %s | %s/%s |" % (i, fmt(pp), fmt(ps), fmt(po), fmt(a[0], a[1]), fmt(b[0], b[1]),
          ("%.2f" % (b[0] / ps)) if b[0] and ps else "-", rows.get(q, "-"), b[2]))
    if None not in (pp, ps, po, a[0], b[0]):
        n += 1
        for j, x in enumerate((pp, ps, po, a[0], b[0])): s[j] += x
print("sum of %d queries measured everywhere: PG par %.1f, PG 1 proc %.1f, PG 1 proc 24.11 %.1f, r15d %.1f, PR 129 %.1f" % (n, *s))
