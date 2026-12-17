"""p129_catcmp.py <dir>: catalog A/B of p129ab.cmd - per suite the plans (prepare rows, without rows/cost),
the status, the checksum and the measured time of r15d and p129."""
import csv, glob, os, re, sys
csv.field_size_limit(10 ** 8)
d = sys.argv[1]
SUITES = ["tpch", "jcch-norm", "jcch-skew", "dsb-s1", "dsb-s2", "job", "job-light", "job-complex", "ceb-imdb-regen",
          "scale", "synthetic", "stats-ceb", "stats-ceb-single", "stats-ceb-subplans"]
def load(fn):
    plan, meas = {}, {}
    if not os.path.exists(fn): return None
    for r in csv.DictReader(open(fn, encoding="utf-8", newline="")):
        if r["kind"] == "prepare":
            plan[r["qid"]] = re.sub(r"\((rows|cost)=[^)]*\)", "", r["dplan"] or r["error"] or "")
        elif r["kind"] == "measured":
            meas[r["qid"]] = (r["status"], float(r["exec_ms"]) / 1000 if r["exec_ms"] else None, r["rows"], r["checksum"])
    return plan, meas
print("%-19s %5s %6s %6s %9s %9s %6s %5s %5s %5s" % ("suite", "qry", "plan≠", "stat≠", "base s", "new s", "ratio", "res≠", "slow", "fast"))
tb = tn = 0; notes = []
for s in SUITES:
    A, B = load(os.path.join(d, "p129_r15d_%s.csv" % s)), load(os.path.join(d, "p129_p129_%s.csv" % s))
    if not A or not B:
        print("%-19s missing" % s); continue
    qs = sorted(set(A[1]) & set(B[1]))
    pl = [q for q in qs if A[0].get(q) != B[0].get(q)]
    st = [q for q in qs if A[1][q][0] != B[1][q][0]]
    both = [q for q in qs if A[1][q][0] == "ok" and B[1][q][0] == "ok"]
    rs = [q for q in both if (A[1][q][2], A[1][q][3]) != (B[1][q][2], B[1][q][3])]
    sa = sum(A[1][q][1] for q in both); sb = sum(B[1][q][1] for q in both)
    slow = [q for q in both if max(A[1][q][1], B[1][q][1]) > 1 and B[1][q][1] > 1.25 * A[1][q][1]]
    fast = [q for q in both if max(A[1][q][1], B[1][q][1]) > 1 and B[1][q][1] < 0.8 * A[1][q][1]]
    tb += sa; tn += sb
    print("%-19s %5d %6d %6d %9.1f %9.1f %6.3f %5d %5d %5d" % (s, len(qs), len(pl), len(st), sa, sb, sb / sa if sa else 0, len(rs), len(slow), len(fast)))
    for name, lst in (("plan", pl), ("status", st), ("result", rs)):
        if lst: notes.append("%s %s: %s" % (s, name, lst[:15]))
    for q in slow + fast:
        notes.append("%s %s: %.2f -> %.2f s%s" % (s, q, A[1][q][1], B[1][q][1], " (plan changed)" if q in pl else ""))
print("%-19s %5s %6s %6s %9.1f %9.1f %6.3f" % ("total", "", "", "", tb, tn, tn / tb if tb else 0))
print("\n".join(notes))
