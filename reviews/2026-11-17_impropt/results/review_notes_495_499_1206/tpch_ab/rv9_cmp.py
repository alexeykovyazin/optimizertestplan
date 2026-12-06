"""rv9_cmp.py <dir> - compares the three builds of the job rv9 (TPC-H SF1).
For every query: the median of the three round medians per build, the ratios, the plan and the result checks."""
import collections
import csv
import glob
import os
import re
import statistics
import sys

csv.field_size_limit(10 ** 8)
d = sys.argv[1]
BUILDS = ("rv9p", "rv9h", "rv9f")
times = collections.defaultdict(lambda: collections.defaultdict(list))  # qid -> build -> round medians
plans = collections.defaultdict(lambda: collections.defaultdict(set))   # qid -> build -> plan hashes
sums = collections.defaultdict(lambda: collections.defaultdict(set))    # qid -> build -> checksums
bad = []
dplan = {}
for b in BUILDS:
    for fn in sorted(glob.glob(os.path.join(d, "rv9_%s_*.csv" % b))):
        run = collections.defaultdict(list)
        for r in csv.DictReader(open(fn, encoding="utf-8", newline="")):
            q = r["qid"]
            if r["kind"] == "prepare":
                plans[q][b].add(r["plan_hash"])
                dplan[(q, b)] = r["dplan"]
            elif r["kind"] == "measured":
                if r["status"] != "ok" or r["check"] not in ("ok", "MISMATCH", "n/a", "FINISHED-WAS-TIMEOUT"):
                    bad.append((os.path.basename(fn), q, r["status"], r["check"]))
                if r["exec_ms"]:
                    run[q].append(float(r["exec_ms"]))
                if r["checksum"]:
                    sums[q][b].add((r["rows"], r["checksum"]))
        for q, v in run.items():
            times[q][b].append(statistics.median(v))

print("%-8s %8s %8s %8s  %6s %6s  %s" % ("query", "before", "tip", "fixed", "tip/b", "fix/tip", "notes"))
tot = collections.Counter()
for q in sorted(times):
    m = {b: (statistics.median(times[q][b]) / 1000 if times[q][b] else None) for b in BUILDS}
    notes = []
    if not (plans[q]["rv9p"] == plans[q]["rv9h"]):
        notes.append("plan before!=tip")
    if not (plans[q]["rv9h"] == plans[q]["rv9f"]):
        notes.append("plan tip!=fixed")
    shape = {x: re.sub(r"[0-9.]+[KMG]?", "#", dplan.get((q, x), "")) for x in BUILDS}
    if shape["rv9p"] != shape["rv9h"]:
        notes.append("explain before!=tip")
    if shape["rv9h"] != shape["rv9f"]:
        notes.append("explain tip!=fixed")
    if any(len(plans[q][b]) > 1 for b in BUILDS):
        notes.append("plan unstable")
    allsums = set().union(*[sums[q][b] for b in BUILDS])
    if len(allsums) > 1:
        notes.append("RESULT DIFFERS")
    rng = " ".join("%s:%s" % (b[-1], "/".join("%.2f" % (t / 1000) for t in times[q][b])) for b in BUILDS)
    f = lambda x: "%8.2f" % x if x is not None else "%8s" % "-"
    r1 = "%6.2f" % (m["rv9h"] / m["rv9p"]) if m["rv9h"] and m["rv9p"] else "%6s" % "-"
    r2 = "%6.2f" % (m["rv9f"] / m["rv9h"]) if m["rv9f"] and m["rv9h"] else "%6s" % "-"
    print("%-8s %s %s %s  %s %s  %s | %s" % (q, f(m["rv9p"]), f(m["rv9h"]), f(m["rv9f"]), r1, r2, "; ".join(notes), rng))
    if all(m[b] is not None for b in BUILDS) and len(times[q]["rv9p"]) == 3:
        for b in BUILDS:
            tot[b] += m[b]
print("sum      %8.2f %8.2f %8.2f" % (tot["rv9p"], tot["rv9h"], tot["rv9f"]))
print("bad rows:", bad if bad else "none")
if len(sys.argv) > 2:
    for q in sys.argv[2:]:
        for b in BUILDS:
            print("=====", q, b)
            print(dplan.get((q, b), ""))
