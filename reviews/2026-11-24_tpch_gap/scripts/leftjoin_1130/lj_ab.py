"""lj_ab.py <dir> - the rotated control: the median time of every query per build and round, the CPU probe."""
import csv, glob, os, re, statistics, sys
csv.field_size_limit(10**9)
d = sys.argv[1]
res, probe = {}, {}
for f in sorted(glob.glob(os.path.join(d, "ljab_*_r*.csv"))):
    m = re.match(r"ljab_(\w+?)_r(\d)\.csv", os.path.basename(f))
    b, r = m.group(1), int(m.group(2))
    acc = {}
    for x in csv.DictReader(open(f, encoding="utf-8", errors="replace")):
        if x["kind"] == "measured" and x["status"] == "ok":
            acc.setdefault(x["qid"], []).append(float(x["exec_ms"]) / 1000)
    if len(acc) == 5 and all(len(v) == 3 for v in acc.values()):
        res[(b, r)] = {q: statistics.median(v) for q, v in acc.items()}
log = os.path.join(d, "ljab.log")
order = []
if os.path.exists(log):
    for l in open(log, encoding="utf-8", errors="replace"):
        m = re.match(r"cpu probe (before|after)_(\w+?)_r(\d): ([\d.]+) s", l)
        if m:
            probe[(m.group(2), int(m.group(3)), m.group(1))] = float(m.group(4))
        m = re.match(r"(\w+) r(\d) done", l)
        if m:
            order.append((m.group(1), int(m.group(2))))
qs = ["tpch_01", "tpch_03", "tpch_06", "tpch_12", "tpch_19"]
print("pass  build round  " + "  ".join(q[-2:].rjust(6) for q in qs) + "     sum   cpu before/after")
for i, (b, r) in enumerate(order, 1):
    if (b, r) in res:
        v = res[(b, r)]
        print("%4d  %-5s %d      %s  %6.2f   %.3f / %.3f" % (i, b, r, "  ".join("%6.2f" % v[q] for q in qs), sum(v.values()),
              probe.get((b, r, "before"), 0), probe.get((b, r, "after"), 0)))
print()
print("build  rounds  " + "  ".join(q[-2:].rjust(6) for q in qs) + "     sum   (the median over the rounds; min-max of the sum)")
for b in ("lt3", "ljb", "ljt", "ljf"):
    rr = [res[k] for k in res if k[0] == b]
    if rr:
        sums = [sum(v.values()) for v in rr]
        print("%-5s  %d       %s  %6.2f   (%.2f-%.2f)" % (b, len(rr), "  ".join("%6.2f" % statistics.median([v[q] for v in rr]) for q in qs),
              statistics.median(sums), min(sums), max(sums)))
