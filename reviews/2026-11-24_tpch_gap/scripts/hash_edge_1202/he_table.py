"""he_table.py <dir> - the table of the hash edge check (note 4.80).

<dir> holds he_<pass>_<suite>.csv (the passes off1, on1, on2, off2: JoinOrderHashEdges false and true) written by
tg_ab3.py, and he_pg/ser_r<N>/<s1|s2>_<query>.csv (PostgreSQL in one process).
Prints one line per query: the PostgreSQL time, the Firebird time of every pass, the ratio on / off.
"""
import csv
import os
import re
import statistics
import sys

csv.field_size_limit(10**9)
d = sys.argv[1]
PASSES = ["off1", "on1", "on2", "off2", "on3"]


def load(tag):
    out = {}
    for f in sorted(os.listdir(d)):
        m = re.match(r"he_%s_(.+)\.csv$" % tag, f)
        if not m:
            continue
        suite = m.group(1)
        acc, plans = {}, {}
        for r in csv.DictReader(open(os.path.join(d, f), encoding="utf-8", errors="replace")):
            if r["kind"] == "prepare":
                plans[r["qid"]] = r["plan_hash"]
            if r["kind"] == "measured":
                acc.setdefault(r["qid"], []).append(r)
        for q, rows in acc.items():
            ok = [float(r["exec_ms"]) for r in rows if r["status"] == "ok"]
            out[(suite, q)] = dict(
                ms=statistics.median(ok) if ok else None,
                status="/".join(sorted({r["status"] for r in rows})),
                sum="/".join(sorted({r["checksum"] for r in rows if r["status"] == "ok"})),
                rows="/".join(sorted({r["rows"] for r in rows if r["status"] == "ok"})),
                plan=plans.get(q, ""))
    return out


def pg():
    acc, rows = {}, {}
    base = os.path.join(d, "he_pg")
    for rnd in (1, 2, 3):
        p = os.path.join(base, "ser_r%d" % rnd)
        if not os.path.isdir(p):
            continue
        for f in os.listdir(p):
            if not f.endswith(".csv"):
                continue
            text = open(os.path.join(p, f), encoding="utf-8", errors="replace").read()
            m = re.findall(r"Time: ([\d.,]+) ms", text)
            scale, q = f[:2], f[3:-4]
            key = ("dsb-" + scale, q)
            if m:
                acc.setdefault(key, []).append(float(m[-1].replace(",", ".")))
            rows[key] = len([l for l in text.splitlines() if l and not l.startswith("Time:")])
            err = open(os.path.join(p, f[:-4] + ".err"), encoding="utf-8", errors="replace").read().strip()
            if err:
                print("PG stderr", f, err[:200])
    return {k: statistics.median(v) for k, v in acc.items()}, rows


data = {t: load(t) for t in PASSES}
p, prow = pg()
keys = sorted(set().union(*[set(x) for x in data.values()]))


def sec(x):
    if not x:
        return "-"
    return ("%.2f" % (x["ms"] / 1000)) if x["ms"] is not None else x["status"]


def best(a, b):
    v = [x["ms"] for x in (a, b) if x and x["ms"] is not None]
    return min(v) if v else None


print("| suite | query | PostgreSQL | off1 | on1 | on2 | off2 | on3 (final build) | on/off | rows fb/pg | checksum | plan |")
print("|---|---|---|---|---|---|---|---|---|---|---|---|")
tot_off = tot_on = 0.0
for k in keys:
    c = [data[t].get(k) for t in PASSES]
    off, on = best(c[0], c[3]), (c[4]["ms"] if c[4] and c[4]["ms"] is not None else best(c[1], c[2]))
    if off and on:
        tot_off += off
        tot_on += on
    sums = {x["sum"] for x in c if x and x["sum"]}
    plans_off = {x["plan"] for x in (c[0], c[3]) if x}
    plans_on = {x["plan"] for x in (c[1], c[2]) if x}
    rows = next((x["rows"] for x in c if x and x["rows"]), "-")
    print("| %s | %s | %s | %s | %s | %s | %s | %s | %s | %s/%s | %s | %s |" % (
        k[0], k[1], ("%.2f" % (p[k] / 1000)) if k in p else "-", sec(c[0]), sec(c[1]), sec(c[2]), sec(c[3]), sec(c[4]),
        ("%.3f" % (on / off)) if off and on else "-", rows, prow.get(k, "-"),
        "same" if len(sums) == 1 else "DIFFERENT" if sums else "-",
        "same" if plans_off == ({c[4]["plan"]} if c[4] else plans_on) else "different"))
print("sum of the best times: off %.2f s, on %.2f s" % (tot_off / 1000, tot_on / 1000))
