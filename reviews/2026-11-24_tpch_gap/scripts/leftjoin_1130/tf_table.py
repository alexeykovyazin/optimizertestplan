"""tf_table.py <dir with tpchfull_<tag>_fast.csv / _slow.csv> <tpchgap_pg_times.csv> <tag> [<tag>...]
The timing table of the 22 TPC-H queries for the given result tags (the median of the measured runs, seconds),
with PostgreSQL in one process next to them; then the checksums and the plans that differ between the tags."""
import csv
import os
import statistics
import sys

csv.field_size_limit(10**9)
d, pgfile, tags = sys.argv[1], sys.argv[2], sys.argv[3:]


def fb(path):
    acc, plans = {}, {}
    if not os.path.exists(path):
        return {}
    for r in csv.DictReader(open(path, encoding="utf-8", errors="replace")):
        if r["kind"] == "prepare":
            plans[r["qid"]] = (r["plan_hash"], r["plan"])
        if r["kind"] == "measured":
            acc.setdefault(r["qid"], []).append(r)
    out = {}
    for q, rows in acc.items():
        ok = [float(r["exec_ms"]) for r in rows if r["status"] == "ok"]
        sums = {r["checksum"] for r in rows if r["status"] == "ok"}
        out[q] = dict(ms=statistics.median(ok) if ok else None, n=len(ok), lo=min(ok) if ok else None,
                      hi=max(ok) if ok else None, status=rows[0]["status"], sum="/".join(sorted(sums)),
                      rows="/".join(sorted({r["rows"] for r in rows if r["status"] == "ok"})),
                      plan=plans.get(q, ("", ""))[0], plantext=plans.get(q, ("", ""))[1])
    return out


def pg(path):
    acc = {}
    for r in csv.DictReader(open(path, encoding="utf-8")):
        if r["ms"] and not r["error"]:
            acc.setdefault((r["qid"], r["mode"]), []).append(float(r["ms"]))
    return {k: statistics.median(v) for k, v in acc.items()}


res = {}
for t in tags:
    r = fb(os.path.join(d, "tpchfull_%s_fast.csv" % t))
    r.update(fb(os.path.join(d, "tpchfull_%s_slow.csv" % t)))
    res[t] = r
pgt = pg(pgfile)
modes = sorted({m for (_, m) in pgt})
pgmode = [m for m in modes if "ser" in m.lower() or "1" in m] or modes
print("pg modes:", modes, "used:", pgmode[0])


def cell(t, q):
    x = res[t].get(q)
    if not x:
        return "-"
    return ("%.2f" % (x["ms"] / 1000)) if x["ms"] is not None else x["status"]


print("| Query | PostgreSQL | " + " | ".join(tags) + " |")
print("|---|---|" + "---|" * len(tags))
tot = {t: 0.0 for t in tags}
totpg = 0.0
common = []
for i in range(1, 23):
    q = "tpch_%02d" % i
    p = pgt.get((q, pgmode[0]))
    print("| %d | %s | %s |" % (i, ("%.2f" % (p / 1000)) if p else "-", " | ".join(cell(t, q) for t in tags)))
    if p and all(res[t].get(q) and res[t][q]["ms"] is not None for t in tags) and i not in (17, 20, 22):
        common.append(i)
        totpg += p / 1000
        for t in tags:
            tot[t] += res[t][q]["ms"] / 1000
print("sum over", len(common), "queries:", "PG %.1f" % totpg, " ".join("%s %.1f (x%.2f)" % (t, tot[t], tot[t] / totpg) for t in tags))
print("== runs per query and spread (hi/lo), first tag:",
      " ".join("%s:%d/%.2f" % (q[-2:], x["n"], (x["hi"] / x["lo"]) if x["lo"] else 0) for q, x in sorted(res[tags[0]].items())))
print("== checksums that differ between the tags:")
for i in range(1, 23):
    q = "tpch_%02d" % i
    s = {t: res[t][q]["sum"] for t in tags if q in res[t] and res[t][q]["ms"] is not None}
    if len(set(s.values())) > 1:
        print(" ", q, s)
print("== plan hashes that differ between the tags:")
for i in range(1, 23):
    q = "tpch_%02d" % i
    s = {t: res[t][q]["plan"] for t in tags if q in res[t]}
    if len(set(s.values())) > 1:
        print(" ", q, {t: v[-6:] for t, v in s.items()})
        for t in tags:
            if q in res[t]:
                print("    %s: %s" % (t, " ".join(res[t][q]["plantext"].split())[:330]))
