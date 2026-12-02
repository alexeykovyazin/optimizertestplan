"""dsb_table.py <dir> [<out csv>] - the full DSB run: Firebird against PostgreSQL in one process.

<dir> holds dsbfull_fb_<suite>.csv (tg_ab3.py: a warm-up and three measured runs, the limit 120 s) and
dsbfull_pg/ser_r<N>/<s1|s2>_<query>.csv with .err (psql, rounds 1-3 are measured) and
dsbfull_pg/ser_slow/ (the templates 032 and 081: one run).
Prints the summary, the ratio classes, the templates with the largest gap and the row count differences.
Writes one line per query to <out csv>.
"""
import csv
import math
import os
import re
import statistics
import sys

csv.field_size_limit(10**9)
d = sys.argv[1]
FB_LIMIT, PG_LIMIT = 120.0, 300.0


def fb():
    out = {}
    for suite in ("dsb-s1", "dsb-s2"):
        p = os.path.join(d, "dsbfull_fb_%s.csv" % suite)
        if not os.path.exists(p):
            continue
        acc, plans = {}, {}
        for r in csv.DictReader(open(p, encoding="utf-8", errors="replace")):
            if r["kind"] == "prepare":
                plans[r["qid"]] = r["plan"]
            if r["kind"] in ("measured", "warmup"):
                acc.setdefault(r["qid"], []).append(r)
        for q, rows in acc.items():
            ok = [float(r["exec_ms"]) / 1000 for r in rows if r["status"] == "ok" and r["kind"] == "measured"]
            st = "ok" if ok else "/".join(sorted({r["status"] for r in rows}))
            out[(suite, q)] = dict(s=statistics.median(ok) if ok else None, status=st,
                                   rows=next((r["rows"] for r in rows if r["status"] == "ok"), ""),
                                   sums=len({r["checksum"] for r in rows if r["status"] == "ok"}),
                                   plan=plans.get(q, ""),
                                   error=next((r["error"] for r in rows if r["status"] != "ok"), ""))
    return out


def pg():
    out = {}
    base = os.path.join(d, "dsbfull_pg")
    acc, rows, errs = {}, {}, {}
    for rnd in (1, 2, 3):
        p = os.path.join(base, "ser_r%d" % rnd)
        if not os.path.isdir(p):
            continue
        for f in os.listdir(p):
            if not f.endswith(".csv"):
                continue
            key = ("dsb-" + f[:2], f[3:-4])
            text = open(os.path.join(p, f), encoding="utf-8", errors="replace").read()
            m = re.findall(r"Time: ([\d.,]+) ms", text)
            ep = os.path.join(p, f[:-4] + ".err")
            err = open(ep, encoding="utf-8", errors="replace").read().strip() if os.path.exists(ep) else ""
            if err:
                errs[key] = err.splitlines()[0][:160]
            if m and "ERROR" not in err:
                # the last Time line is the query (the first one is SET statement_timeout)
                acc.setdefault(key, []).append(float(m[-1].replace(",", ".")) / 1000)
                rows[key] = len([l for l in text.splitlines() if not l.startswith("Time:")])
            else:
                acc.setdefault(key, [])
    # the slow templates were run once (ser_slow)
    p = os.path.join(base, "ser_slow")
    if os.path.isdir(p):
        for f in os.listdir(p):
            if not f.endswith(".csv"):
                continue
            key = ("dsb-" + f[:2], f[3:-4])
            text = open(os.path.join(p, f), encoding="utf-8", errors="replace").read()
            m = re.findall(r"Time: ([\d.,]+) ms", text)
            ep = os.path.join(p, f[:-4] + ".err")
            err = open(ep, encoding="utf-8", errors="replace").read().strip() if os.path.exists(ep) else ""
            if err:
                errs[key] = err.splitlines()[0][:160]
            if m and "ERROR" not in err:
                acc[key] = [float(m[-1].replace(",", ".")) / 1000]
                rows[key] = len([l for l in text.splitlines() if not l.startswith("Time:")])
            else:
                acc.setdefault(key, [])
    for key, v in acc.items():
        e = errs.get(key, "")
        st = "ok" if v else ("timeout" if "statement timeout" in e else "error")
        out[key] = dict(s=statistics.median(v) if v else None, status=st, rows=rows.get(key, ""), error=e)
    return out


F, P = fb(), pg()
keys = sorted(set(F) | set(P))
print("queries: firebird %d, postgresql %d" % (len(F), len(P)))
for name, X in (("firebird", F), ("postgresql", P)):
    st = {}
    for v in X.values():
        st[v["status"]] = st.get(v["status"], 0) + 1
    print("  %s statuses: %s" % (name, st))

if len(sys.argv) > 2:
    with open(sys.argv[2], "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(["suite", "query", "pg_s", "fb_s", "fb_to_pg", "pg_status", "fb_status", "pg_rows", "fb_rows", "fb_plan"])
        for k in keys:
            a, b = P.get(k), F.get(k)
            w.writerow([k[0], k[1], "%.3f" % a["s"] if a and a["s"] is not None else "",
                        "%.3f" % b["s"] if b and b["s"] is not None else "",
                        "%.2f" % (b["s"] / a["s"]) if a and b and a["s"] and b["s"] is not None else "",
                        a["status"] if a else "", b["status"] if b else "", a["rows"] if a else "",
                        b["rows"] if b else "", " ".join(b["plan"].split()) if b else ""])

both = [k for k in keys if P.get(k) and F.get(k) and P[k]["s"] is not None and F[k]["s"] is not None]
print("measured on both: %d" % len(both))
sp, sf = sum(P[k]["s"] for k in both), sum(F[k]["s"] for k in both)
ratios = [F[k]["s"] / max(P[k]["s"], 0.001) for k in both]
print("  sum: postgresql %.1f s, firebird %.1f s, ratio of the sums %.2f" % (sp, sf, sf / sp))
print("  geometric mean of the ratio firebird / postgresql: %.2f, median %.2f" % (
    math.exp(sum(math.log(r) for r in ratios) / len(ratios)), statistics.median(ratios)))
for suite in ("dsb-s1", "dsb-s2"):
    kk = [k for k in both if k[0] == suite]
    if kk:
        print("  %s: n=%d postgresql %.1f s firebird %.1f s" % (suite, len(kk), sum(P[k]["s"] for k in kk), sum(F[k]["s"] for k in kk)))
print("ratio classes (firebird / postgresql), queries measured on both:")
for lo, hi, name in ((0, 0.5, "firebird faster 2 times or more"), (0.5, 0.8, "firebird faster, 1.25 - 2 times"),
                     (0.8, 1.25, "about the same (0.8 - 1.25)"), (1.25, 2, "slower, 1.25 - 2 times"),
                     (2, 5, "slower, 2 - 5 times"), (5, 20, "slower, 5 - 20 times"), (20, 1e9, "slower, 20 times or more")):
    kk = [k for k, r in zip(both, ratios) if lo <= r < hi]
    print("  %-34s %4d   pg %.1f s  fb %.1f s" % (name, len(kk), sum(P[k]["s"] for k in kk), sum(F[k]["s"] for k in kk)))

fbto = [k for k in keys if F.get(k) and F[k]["s"] is None]
print("firebird not measured: %d" % len(fbto))
for k in fbto:
    a = P.get(k)
    print("  %s %s fb=%s pg=%s %s" % (k[0], k[1], F[k]["status"], ("%.2f" % a["s"]) if a and a["s"] is not None else (a["status"] if a else "-"), F[k]["error"][:90]))
pgto = [k for k in keys if P.get(k) and P[k]["s"] is None]
print("postgresql not measured: %d" % len(pgto))
for k in pgto:
    b = F.get(k)
    print("  %s %s pg=%s fb=%s %s" % (k[0], k[1], P[k]["status"], ("%.2f" % b["s"]) if b and b["s"] is not None else (b["status"] if b else "-"), P[k]["error"][:90]))


def template(q):
    return re.sub(r"_\d\d$", "", q)


tm = {}
for k in keys:
    tm.setdefault(template(k[1]), []).append(k)
rowsT = []
for t, kk in tm.items():
    ok = [k for k in kk if k in both]
    fto = sum(1 for k in kk if F.get(k) and F[k]["s"] is None)
    pgs = sum(P[k]["s"] for k in ok)
    fbs = sum(F[k]["s"] for k in ok)
    # a query Firebird did not finish counts with its limit
    fbs_l = fbs + sum(FB_LIMIT for k in kk if F.get(k) and F[k]["s"] is None and P.get(k) and P[k]["s"] is not None)
    pgs_l = pgs + sum(P[k]["s"] for k in kk if F.get(k) and F[k]["s"] is None and P.get(k) and P[k]["s"] is not None)
    rowsT.append((t, len(kk), len(ok), fto, pgs, fbs, pgs_l, fbs_l))
print("templates: %d" % len(rowsT))
print("the templates with the largest loss of time (firebird - postgresql, a firebird timeout counts as %d s):" % FB_LIMIT)
print("| template | queries | fb timeouts | postgresql, s | firebird, s | ratio |")
for t, n, nok, fto, pgs, fbs, pgs_l, fbs_l in sorted(rowsT, key=lambda r: r[6] - r[7])[:25]:
    print("| %s | %d | %d | %.2f | %s%.1f | %.1f |" % (t, n, fto, pgs_l, ">" if fto else "", fbs_l, fbs_l / max(pgs_l, 0.001)))
print("the templates where firebird is faster (by the time won):")
for t, n, nok, fto, pgs, fbs, pgs_l, fbs_l in sorted(rowsT, key=lambda r: r[7] - r[6])[:12]:
    if fbs_l < pgs_l:
        print("| %s | %d | %d | %.2f | %.2f | %.2f |" % (t, n, fto, pgs_l, fbs_l, fbs_l / max(pgs_l, 0.001)))
tot_pg = sum(r[6] for r in rowsT)
tot_fb = sum(r[7] for r in rowsT)
print("all the queries postgresql measured, a firebird timeout as %d s: postgresql %.1f s, firebird %.1f s, ratio %.1f" % (
    FB_LIMIT, tot_pg, tot_fb, tot_fb / tot_pg))

diff = [k for k in both if str(F[k]["rows"]) != str(P[k]["rows"])]
print("row counts that differ: %d" % len(diff))
for k in diff[:40]:
    print("  %s %s fb=%s pg=%s" % (k[0], k[1], F[k]["rows"], P[k]["rows"]))
uns = [k for k in keys if F.get(k) and F[k]["sums"] > 1]
print("firebird queries whose checksum differs between the runs: %d %s" % (len(uns), [k[1] for k in uns][:20]))
