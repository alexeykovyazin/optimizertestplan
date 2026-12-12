"""rvy2_cmp.py <dir> - compares the four settings of the job rvy2 (ten DSB SF1 queries).
For every query: the median of the three round medians per setting, the ratio to "off", the plan and the result."""
import collections
import csv
import glob
import os
import re
import statistics
import sys

csv.field_size_limit(10 ** 8)
d = sys.argv[1]
SETS = ("off", "te", "sj", "all")
times = collections.defaultdict(lambda: collections.defaultdict(list))
shape = collections.defaultdict(lambda: collections.defaultdict(set))
sums = collections.defaultdict(lambda: collections.defaultdict(set))
bad = []
for fn in sorted(glob.glob(os.path.join(d, "rvy2_*_r*_dsb-s*.csv"))):
    m = re.match(r"rvy2_(\w+)_r(\d)_(dsb-s\d)\.csv", os.path.basename(fn))
    setting, suite = m.group(1), m.group(3)
    run = collections.defaultdict(list)
    for r in csv.DictReader(open(fn, encoding="utf-8", newline="")):
        q = suite[-2:] + "/" + r["qid"]
        if r["kind"] == "prepare":
            shape[q][setting].add(re.sub(r"\((rows|cost)=[^)]*\)", "", r["dplan"]))
        elif r["kind"] == "measured":
            if r["status"] != "ok":
                bad.append((os.path.basename(fn), q, r["status"]))
            if r["exec_ms"]:
                run[q].append(float(r["exec_ms"]))
            if r["checksum"]:
                sums[q][setting].add((r["rows"], r["checksum"]))
    for q, v in run.items():
        times[q][setting].append(statistics.median(v))

print("%-14s %7s %7s %7s %7s | %6s %6s %6s | %s" % ("query", "off", "te", "sj", "all", "te/off", "sj/off", "all/off", "notes"))
tot = collections.Counter()
for q in sorted(times):
    med = {s: (statistics.median(times[q][s]) / 1000 if times[q][s] else None) for s in SETS}
    notes = []
    for s in SETS[1:]:
        if shape[q][s] != shape[q]["off"]:
            notes.append("plan " + s)
    if any(len(shape[q][s]) > 1 for s in SETS):
        notes.append("plan unstable")
    if len(set().union(*[sums[q][s] for s in SETS])) > 1:
        notes.append("RESULT DIFFERS")
    f = lambda x: "%7.2f" % x if x is not None else "%7s" % "-"
    r = lambda s: "%6.2f" % (med[s] / med["off"]) if med[s] and med["off"] else "%6s" % "-"
    rows = ",".join(sorted(set(x[0] for s in SETS for x in sums[q][s])))
    print("%-14s %s %s %s %s | %s %s %s | %s; rows %s" % (q, f(med["off"]), f(med["te"]), f(med["sj"]), f(med["all"]),
                                                       r("te"), r("sj"), r("all"), ", ".join(notes), rows))
    for s in SETS:
        if med[s] is not None:
            tot[s] += med[s]
print("%-14s %7.2f %7.2f %7.2f %7.2f | %6.2f %6.2f %6.2f |" % ("sum", tot["off"], tot["te"], tot["sj"], tot["all"],
      tot["te"] / tot["off"], tot["sj"] / tot["off"], tot["all"] / tot["off"]))
print("rounds:")
for q in sorted(times):
    print("  %-14s %s" % (q, "  ".join("%s:%s" % (s, "/".join("%.2f" % (t / 1000) for t in times[q][s])) for s in SETS)))
print("not ok:", bad if bad else "none")
