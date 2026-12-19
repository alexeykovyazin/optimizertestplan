"""sprd_table.py <folder with sprd_<build>_<suite>_r<N>.csv> <PostgreSQL table csv> [<out csv>]

DSB SF1 on the stand: build spr0 (page copy off) against build spr4 (page copy on), 3 rounds of the job sprd.cmd,
and the PostgreSQL times of the run of 17.12.2026 (columns suite, query, pg_s, pg_status of dsb_table_p129.csv).
The time of a query is the median of the measured runs of the rounds. Prints the sums, the ratios to PostgreSQL,
the ratio classes and the templates; writes one line per query to <out csv>.
"""
import csv
import glob
import math
import os
import re
import statistics
import sys

csv.field_size_limit(10**9)
d, pgcsv = sys.argv[1], sys.argv[2]
BUILDS = ("spr0", "spr4")
SLOW = ("dsb_032", "dsb_081", "dsb_092")

runs = {}      # (build, suite, query) -> {round: seconds}
info = {}      # (build, suite, query) -> dict(fetches, checksum set, plan hash set, statuses)
for p in sorted(glob.glob(os.path.join(d, "sprd_*_r?.csv"))):
    m = re.match(r"sprd_(spr\d)_(dsb-s\d)_r(\d)\.csv", os.path.basename(p))
    b, suite, rnd = m.group(1), m.group(2), int(m.group(3))
    for r in csv.DictReader(open(p, encoding="utf-8", errors="replace")):
        k = (b, suite, r["qid"])
        i = info.setdefault(k, dict(fetches=None, sums=set(), plans=set(), bad=set()))
        if r["kind"] == "prepare":
            i["plans"].add(r["plan_hash"])
        if r["kind"] in ("measured", "warmup") and r["status"] != "ok":
            i["bad"].add(r["status"])
        if r["kind"] == "measured" and r["status"] == "ok":
            runs.setdefault(k, {})[rnd] = float(r["exec_ms"]) / 1000
            i["sums"].add(r["checksum"])
            if r.get("fetches"):
                i["fetches"] = int(r["fetches"])

pg = {(r["suite"], r["query"]): (float(r["pg_s"]) if r["pg_status"] == "ok" and r["pg_s"] else None)
      for r in csv.DictReader(open(pgcsv, encoding="utf-8"))}

queries = sorted({(k[1], k[2]) for k in info})
med = {k: statistics.median(v.values()) for k, v in runs.items()}
rounds = sorted({r for v in runs.values() for r in v})
print("queries: %d; rounds: %s" % (len(queries), rounds))
for b in BUILDS:
    ok = [q for q in queries if (b,) + q in med]
    bad = {}
    for q in queries:
        if (b,) + q not in med:
            bad["/".join(sorted(info.get((b,) + q, {}).get("bad", {"no run"})))] = bad.get("/".join(sorted(info.get((b,) + q, {}).get("bad", {"no run"}))), 0) + 1
    print("  %s: measured %d, not measured %s" % (b, len(ok), bad or "-"))

both = [q for q in queries if all((b,) + q in med for b in BUILDS)]
diff_sum = [q for q in both if len(info[("spr0",) + q]["sums"] | info[("spr4",) + q]["sums"]) > 1]
diff_plan = [q for q in both if info[("spr0",) + q]["plans"] != info[("spr4",) + q]["plans"]]
print("measured on both builds: %d; different checksums: %d %s; different plans: %d %s"
      % (len(both), len(diff_sum), [q[1] for q in diff_sum][:8], len(diff_plan), [q[1] for q in diff_plan][:8]))


def tmpl(q):
    return re.sub(r"_\d\d(_\d)?$", "", q)


def line(name, qs):
    a = sum(med[("spr0",) + q] for q in qs)
    b = sum(med[("spr4",) + q] for q in qs)
    f0 = sum(info[("spr0",) + q]["fetches"] or 0 for q in qs)
    f1 = sum(info[("spr4",) + q]["fetches"] or 0 for q in qs)
    w = [q for q in qs if pg.get(q)]
    s = "%-28s n=%3d  spr0 %7.1f s  spr4 %7.1f s  (%+.1f %%)  fetches %d -> %d" % (name, len(qs), a, b, 100 * (b / a - 1), f0, f1)
    if w:
        p = sum(pg[q] for q in w)
        r0 = [med[("spr0",) + q] / pg[q] for q in w]
        r1 = [med[("spr4",) + q] / pg[q] for q in w]
        s += "\n%-28s n=%3d  postgresql %7.1f s  spr0 %7.1f s  spr4 %7.1f s; firebird / postgresql: sums %.2f -> %.2f, " \
             "geometric mean %.2f -> %.2f, median %.2f -> %.2f" % (
                 "  with a postgresql time", len(w), p, sum(med[("spr0",) + q] for q in w), sum(med[("spr4",) + q] for q in w),
                 sum(med[("spr0",) + q] for q in w) / p, sum(med[("spr4",) + q] for q in w) / p,
                 math.exp(statistics.mean(map(math.log, r0))), math.exp(statistics.mean(map(math.log, r1))),
                 statistics.median(r0), statistics.median(r1))
    print(s)


fast = [q for q in both if not q[1].startswith(SLOW)]
line("all queries", both)
line("without 032/081/092", fast)
line("only 032/081/092", [q for q in both if q[1].startswith(SLOW)])
for s in ("dsb-s1", "dsb-s2"):
    line(s, [q for q in both if q[0] == s])

print("sums by round (queries measured in every round of both builds):")
full = [q for q in both if all(len(runs[(b,) + q]) == len(rounds) for b in BUILDS)]
for r in rounds:
    a = sum(runs[("spr0",) + q][r] for q in full)
    b = sum(runs[("spr4",) + q][r] for q in full)
    print("  round %d: spr0 %7.1f s  spr4 %7.1f s  (%+.1f %%)" % (r, a, b, 100 * (b / a - 1)))

print("change of one query (spr4 against spr0, medians), queries of 0.1 s or more with the copy off:")
ch = [(100 * (med[("spr4",) + q] / med[("spr0",) + q] - 1), q) for q in both if med[("spr0",) + q] >= 0.1]
cls = [("faster by 30 % or more", -1e9, -30), ("faster by 15 - 30 %", -30, -15), ("faster by 5 - 15 %", -15, -5),
       ("no change (-5 .. +5 %)", -5, 5), ("slower by 5 - 15 %", 5, 15), ("slower by 15 % or more", 15, 1e9)]
for name, lo, hi in cls:
    print("  %-26s %4d" % (name, sum(1 for c, q in ch if lo <= c < hi)))
print("  median change %+.1f %%, queries %d" % (statistics.median(c for c, q in ch), len(ch)))
worst = sorted(ch, reverse=True)[:8]
print("  the largest slowdowns: " + ", ".join("%s %s %+.0f %% (%.2f -> %.2f s; rounds off %s on %s)" % (
    q[0][-2:], q[1], c, med[("spr0",) + q], med[("spr4",) + q],
    "/".join("%.2f" % runs[("spr0",) + q][r] for r in sorted(runs[("spr0",) + q])),
    "/".join("%.2f" % runs[("spr4",) + q][r] for r in sorted(runs[("spr4",) + q]))) for c, q in worst))

print("ratio classes (firebird / postgresql), queries with a postgresql time:")
w = [q for q in both if pg.get(q)]
rc = [("firebird faster 2 times or more", 0, 0.5), ("firebird faster, 1.25 - 2 times", 0.5, 0.8), ("about the same (0.8 - 1.25)", 0.8, 1.25),
      ("slower, 1.25 - 2 times", 1.25, 2), ("slower, 2 - 5 times", 2, 5), ("slower, 5 times or more", 5, 1e9)]
for name, lo, hi in rc:
    print("  %-34s spr0 %4d   spr4 %4d" % (name, sum(1 for q in w if lo <= med[("spr0",) + q] / pg[q] < hi),
                                           sum(1 for q in w if lo <= med[("spr4",) + q] / pg[q] < hi)))

print("templates (sum of the queries of both suites), sorted by the time saved:")
print("| template | queries | postgresql, s | copy off, s | copy on, s | change | off / postgresql | on / postgresql |")
print("|---|---|---|---|---|---|---|---|")
t = {}
for q in both:
    e = t.setdefault(tmpl(q[1]), [0, 0.0, 0.0, 0.0, True])
    e[0] += 1
    e[1] += med[("spr0",) + q]
    e[2] += med[("spr4",) + q]
    if pg.get(q):
        e[3] += pg[q]
    else:
        e[4] = False
for name, (n, a, b, p, okp) in sorted(t.items(), key=lambda x: x[1][2] - x[1][1]):
    print("| %s | %d | %s | %.2f | %.2f | %+.0f %% | %s | %s |" % (
        name[4:], n, "%.2f" % p if okp else "-", a, b, 100 * (b / a - 1) if a else 0,
        "%.2f" % (a / p) if okp and p else "-", "%.2f" % (b / p) if okp and p else "-"))

if len(sys.argv) > 3:
    with open(sys.argv[3], "w", newline="", encoding="utf-8") as f:
        wr = csv.writer(f)
        wr.writerow(["suite", "query", "pg_s", "copy_off_s", "copy_on_s", "change_pct", "fetches_off", "fetches_on",
                     "off_rounds", "on_rounds"])
        for q in both:
            a, b = med[("spr0",) + q], med[("spr4",) + q]
            wr.writerow([q[0], q[1], "%.3f" % pg[q] if pg.get(q) else "", "%.3f" % a, "%.3f" % b,
                         "%+.1f" % (100 * (b / a - 1)) if a else "", info[("spr0",) + q]["fetches"], info[("spr4",) + q]["fetches"],
                         "/".join("%.3f" % runs[("spr0",) + q][r] for r in sorted(runs[("spr0",) + q])),
                         "/".join("%.3f" % runs[("spr4",) + q][r] for r in sorted(runs[("spr4",) + q]))])
