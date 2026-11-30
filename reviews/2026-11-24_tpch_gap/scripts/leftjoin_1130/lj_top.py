"""lj_top.py <dir> - the table of the ten queries with a LEFT JOIN: PostgreSQL in one process, Firebird before the
left join lift (ljb) and with the fixes (ljf). <dir> holds ljtop_<build>_<group>.csv and ljtop_pg/ser_r<N>/."""
import csv
import os
import re
import statistics
import sys

csv.field_size_limit(10**9)
d = sys.argv[1]
ORDER = ["tpch_13", "jcch_norm_13", "jcch_skew_13", "dsb_040_03", "dsb_040_spj_03", "dsb_072_03", "dsb_072_spj_03",
         "dsb_075_03", "horses_fdb_02", "horses_fdb_03"]


def fb(build):
    acc, plans = {}, {}
    for g in ("tpch", "jcch", "dsb", "horses"):
        p = os.path.join(d, "ljtop_%s_%s.csv" % (build, g))
        if not os.path.exists(p):
            continue
        for r in csv.DictReader(open(p, encoding="utf-8", errors="replace")):
            if r["kind"] == "prepare":
                plans[r["qid"]] = r["plan_hash"]
            if r["kind"] == "measured":
                acc.setdefault(r["qid"], []).append(r)
    out = {}
    for q, rows in acc.items():
        ok = [float(r["exec_ms"]) for r in rows if r["status"] == "ok"]
        out[q] = dict(ms=statistics.median(ok) if ok else None, n=len(ok), lo=min(ok) if ok else None,
                      hi=max(ok) if ok else None, status="/".join(sorted({r["status"] for r in rows})),
                      sum="/".join(sorted({r["checksum"] for r in rows if r["status"] == "ok"})),
                      rows="/".join(sorted({r["rows"] for r in rows if r["status"] == "ok"})), plan=plans.get(q, ""))
    return out


def pg():
    acc, rows = {}, {}
    base = os.path.join(d, "ljtop_pg")
    for rnd in (1, 2, 3):
        p = os.path.join(base, "ser_r%d" % rnd)
        if not os.path.isdir(p):
            continue
        for f in os.listdir(p):
            if not f.endswith(".csv"):
                continue
            text = open(os.path.join(p, f), encoding="utf-8", errors="replace").read()
            m = re.findall(r"Time: ([\d.,]+) ms", text)
            if m:
                acc.setdefault(f[:-4], []).append(float(m[-1].replace(",", ".")))
            rows[f[:-4]] = len([l for l in text.splitlines() if l and not l.startswith("Time:")])
            err = open(os.path.join(p, f[:-4] + ".err"), encoding="utf-8", errors="replace").read().strip()
            if err:
                print("PG stderr", f, err[:200])
    return {q: statistics.median(v) for q, v in acc.items()}, rows


b, l = fb("ljb"), fb("ljf")
p, prow = pg()


def cell(x):
    if not x:
        return "-"
    return ("%.2f" % (x["ms"] / 1000)) if x["ms"] is not None else x["status"]


print("| Query | PostgreSQL | Firebird before | Firebird fixed | ratio | spread before/fixed | rows fb/pg | checksum | plan |")
print("|---|---|---|---|---|---|---|---|---|")
for q in ORDER:
    x, y = b.get(q), l.get(q)
    ratio = ("%.2f" % (y["ms"] / x["ms"])) if x and y and x["ms"] and y["ms"] else "-"
    sp = "%s/%s" % (("%.2f" % (x["hi"] / x["lo"])) if x and x["lo"] else "-", ("%.2f" % (y["hi"] / y["lo"])) if y and y["lo"] else "-")
    print("| %s | %s | %s | %s | %s | %s | %s/%s | %s | %s |" % (
        q, ("%.2f" % (p[q] / 1000)) if q in p else "-", cell(x), cell(y), ratio, sp,
        (y or {}).get("rows", "-"), prow.get(q, "-"),
        "same" if x and y and x["sum"] == y["sum"] else "DIFFERENT" if x and y else "-",
        "same" if x and y and x["plan"] == y["plan"] else "different" if x and y else "-"))
