"""spr_table.py <folder> <job> <build A> <build B> - table of a stand A/B job of the runner tg_ab4.py.
Reads <job>_<build>_all_{fast,slow}_r{1,2,3}.csv, prints the median time of the measured run of every query,
the fetches, and checks that the plan and the result checksum are the same in both builds."""
import csv
import glob
import os
import statistics
import sys

folder, job, a, b = sys.argv[1:5]


def load(build):
    t, fetches, plan, check = {}, {}, {}, {}
    for path in sorted(glob.glob(os.path.join(folder, "%s_%s_all_*_r*.csv" % (job, build)))):
        for r in csv.DictReader(open(path, encoding="utf-8")):
            q = r["qid"].replace("tpch_", "")
            if r["kind"] == "prepare":
                plan.setdefault(q, set()).add(r["plan_hash"])
            elif r["exec_ms"] and r["status"] == "ok" and r["kind"] != "warmup":
                t.setdefault(q, []).append(float(r["exec_ms"]) / 1000)
                check.setdefault(q, set()).add(r["checksum"])
                if r["fetches"]:
                    fetches[q] = int(r["fetches"])
    return t, fetches, plan, check


ta, fa, pa, ca = load(a)
tb, fb, pb, cb = load(b)
print("| q | %s | %s | %s - %s | %% | fetches %s | fetches %s | plan | rows | runs |" % (a, b, b, a, a, b))
print("|---|---|---|---|---|---|---|---|---|---|")
sa = sb = 0.0
for q in sorted(ta):
    x, y = statistics.median(ta[q]), statistics.median(tb[q])
    sa += x
    sb += y
    print("| %s | %.2f | %.2f | %+.2f | %+.0f | %s | %s | %s | %s | %d/%d |" % (
        q, x, y, y - x, 100 * (y - x) / x, fa.get(q, ""), fb.get(q, ""),
        "same" if pa[q] == pb[q] and len(pa[q]) == 1 else "DIFF",
        "same" if ca[q] == cb[q] and len(ca[q]) == 1 else "DIFF", len(ta[q]), len(tb[q])))
print("SUM of %d queries: %s %.2f  %s %.2f  (%+.1f %%)" % (len(ta), a, sa, b, sb, 100 * (sb - sa) / sa))
