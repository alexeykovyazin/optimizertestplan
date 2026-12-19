#!/usr/bin/env python3
"""JOB-light: page copy off / on (Firebird) against PostgreSQL.

Usage: sprj_table.py <folder with sprj_<build>_r<N>.csv> <folder with PostgreSQL rounds> [<out csv>]

Firebird files: sprj_spr0_r<N>.csv (page copy off), sprj_spr4_r<N>.csv (page copy on),
written by the trace-based runner (columns qid, kind, status, exec_ms, checksum, plan_hash, fetches).
PostgreSQL folder: <mode>_r<N>/<query>.csv, mode = ser (no parallel workers) or par (default);
each file has the result value in line 1 and the psql line "Time: ... ms".
Round 0 of PostgreSQL is a warm-up and is not used.
"""
import csv
import glob
import hashlib
import math
import os
import re
import statistics as st
import sys

csv.field_size_limit(10 ** 9)
src, pgdir = sys.argv[1], sys.argv[2]
out = sys.argv[3] if len(sys.argv) > 3 else None
OFF, ON = "spr0", "spr4"

fb = {}
for f in glob.glob(os.path.join(src, "sprj_spr?_r?.csv")):
    b, r = re.match(r"sprj_(spr\d)_r(\d)", os.path.basename(f)).groups()
    for x in csv.DictReader(open(f, encoding="utf-8", errors="replace")):
        if x["kind"] != "measured":
            continue
        fb.setdefault(x["qid"], {}).setdefault(b, {})[r] = dict(
            status=x["status"], s=float(x["exec_ms"] or 0) / 1000,
            fetches=int(x["fetches"] or 0), chk=x["checksum"], plan=x["plan_hash"])

pg = {}
for f in glob.glob(os.path.join(pgdir, "*_r?", "*.csv")):
    mode, r = re.match(r"(\w+)_r(\d)", os.path.basename(os.path.dirname(f))).groups()
    q = os.path.basename(f)[:-4]
    text = open(f, encoding="utf-8", errors="replace").read()
    first = text.split("\n")[0].strip()
    m = re.findall(r"Time:\s*([\d\s,.]+?)\s*ms", text)
    err = open(f[:-4] + ".err", encoding="utf-8", errors="replace").read() if os.path.exists(f[:-4] + ".err") else ""
    pg.setdefault(q, {}).setdefault(mode, {})[r] = dict(
        s=float(m[-1].replace("\xa0", "").replace(" ", "").replace(",", ".")) / 1000 if m else None,
        value=int(first) if first.isdigit() else None,
        timeout="statement timeout" in err, error=("ERROR" in err and "statement timeout" not in err))

qs = sorted(fb)
rounds = sorted({r for q in qs for b in fb[q] for r in fb[q][b]})
print(f"queries: {len(qs)}; Firebird rounds: {','.join(rounds)}")
print("not ok:", [(q, b, r) for q in qs for b in fb[q] for r in fb[q][b] if fb[q][b][r]["status"] != "ok"])
print("result differences between builds:", [q for q in qs if len({v["chk"] for b in fb[q] for v in fb[q][b].values()}) > 1])
print("plan differences between builds:", [q for q in qs if len({v["plan"] for b in fb[q] for v in fb[q][b].values()}) > 1])


def med(q, b):
    return st.median(v["s"] for v in fb[q][b].values())


def pgmed(q, mode):
    v = [x["s"] for r, x in pg.get(q, {}).get(mode, {}).items() if r != "0" and x["s"] is not None and not x["timeout"]]
    t = any(x["timeout"] for r, x in pg.get(q, {}).get(mode, {}).items() if r != "0")
    return (None if t or not v else st.median(v)), t


# the same data: PostgreSQL value against the Firebird checksum (one COUNT(*) value per query)
eq = diff = 0
for q in qs:
    for mode in pg.get(q, {}):
        for r, x in pg[q][mode].items():
            if x["value"] is None:
                continue
            c = "sha1:" + hashlib.sha1(repr((x["value"],)).encode()).hexdigest()
            if c == fb[q][ON]["1"]["chk"]:
                eq += 1
            else:
                diff += 1
print(f"PostgreSQL results against Firebird results: equal {eq}, different {diff}")
print("PostgreSQL errors (not timeouts):", [(q, m, r) for q in pg for m in pg[q] for r in pg[q][m] if pg[q][m][r]["error"]])

print("\n== Firebird: sum of times, s ==")
for r in rounds:
    a = sum(fb[q][OFF][r]["s"] for q in qs)
    c = sum(fb[q][ON][r]["s"] for q in qs)
    print(f"round {r}: copy off {a:7.1f}  copy on {c:7.1f}  {100 * (c / a - 1):+.1f} %")
a = sum(med(q, OFF) for q in qs)
c = sum(med(q, ON) for q in qs)
print(f"median : copy off {a:7.1f}  copy on {c:7.1f}  {100 * (c / a - 1):+.1f} %")
f0 = sum(fb[q][OFF]["1"]["fetches"] for q in qs)
f1 = sum(fb[q][ON]["1"]["fetches"] for q in qs)
print(f"fetches: copy off {f0:,}  copy on {f1:,}  {100 * (f1 / f0 - 1):+.1f} %")

ch = sorted((100 * (med(q, ON) / med(q, OFF) - 1), q) for q in qs if med(q, OFF) >= 0.1)
print(f"\n== change of one query (copy off >= 0.1 s): {len(ch)} queries, median {st.median(x[0] for x in ch):+.1f} % ==")
for name, lo, hi in [("faster >= 30 %", -999, -30), ("faster 15-30 %", -30, -15), ("faster 5-15 %", -15, -5),
                     ("no change (+-5 %)", -5, 5), ("slower 5-15 %", 5, 15), ("slower >= 15 %", 15, 999)]:
    print(f"{name:18} {sum(1 for x in ch if lo <= x[0] < hi)}")
print("largest gains and the other end (times by round, copy off | copy on):")
for x in ch[:6] + ch[-4:]:
    q = x[1]
    print(f"  {q} {x[0]:+6.1f} %  {' '.join('%.2f' % fb[q][OFF][r]['s'] for r in rounds)} | "
          f"{' '.join('%.2f' % fb[q][ON][r]['s'] for r in rounds)}")

rows = []
for mode in sorted({m for q in pg for m in pg[q]}):
    pr = sorted({r for q in pg for r in pg[q].get(mode, {})})
    print(f"\n== PostgreSQL mode '{mode}': rounds {','.join(pr)} (round 0 = warm-up) ==")
    for r in pr:
        v = [pg[q][mode][r] for q in qs if r in pg.get(q, {}).get(mode, {})]
        print(f"round {r}: {len(v)} queries, sum {sum(x['s'] or 0 for x in v):7.1f} s, timeouts {sum(1 for x in v if x['timeout'])}")
    tmo = [q for q in qs if pgmed(q, mode)[1]]
    cmpq = [q for q in qs if pgmed(q, mode)[0] is not None]
    p = sum(pgmed(q, mode)[0] for q in cmpq)
    a = sum(med(q, OFF) for q in cmpq)
    c = sum(med(q, ON) for q in cmpq)
    print(f"timeout in PostgreSQL: {tmo}; Firebird there: " +
          ", ".join(f"{q} off {med(q, OFF):.2f} on {med(q, ON):.2f}" for q in tmo))
    print(f"{len(cmpq)} queries: PostgreSQL {p:.1f} s, copy off {a:.1f} s, copy on {c:.1f} s")
    print(f"Firebird / PostgreSQL by sums: copy off {a / p:.2f}, copy on {c / p:.2f}")
    for name, b in (("copy off", OFF), ("copy on", ON)):
        rt = [med(q, b) / pgmed(q, mode)[0] for q in cmpq]
        gm = math.exp(sum(math.log(x) for x in rt) / len(rt))
        cls = [sum(1 for x in rt if lo <= x < hi) for lo, hi in
               [(0, 0.5), (0.5, 0.8), (0.8, 1.25), (1.25, 2), (2, 5), (5, 1e9)]]
        print(f"{name}: geometric mean {gm:.2f}, median {st.median(rt):.2f}; classes "
              f"[faster >=2x, faster 1.25-2x, same, slower 1.25-2x, slower 2-5x, slower >=5x] = {cls}")
    big = sorted(cmpq, key=lambda q: -pgmed(q, mode)[0])[:8]
    print("longest in PostgreSQL (PostgreSQL | copy off | copy on, s):")
    for q in big:
        print(f"  {q} {pgmed(q, mode)[0]:8.2f} | {med(q, OFF):6.2f} | {med(q, ON):6.2f}")
    slow = sorted(cmpq, key=lambda q: -med(q, ON) / pgmed(q, mode)[0])[:8]
    print("largest Firebird / PostgreSQL ratios with the copy on (PostgreSQL | copy off | copy on, s):")
    for q in slow:
        print(f"  {q} {pgmed(q, mode)[0]:8.2f} | {med(q, OFF):6.2f} | {med(q, ON):6.2f}  x{med(q, ON) / pgmed(q, mode)[0]:.2f}")

if out:
    modes = sorted({m for q in pg for m in pg[q]})
    with open(out, "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(["query", "copy_off_s", "copy_on_s", "change_pct", "fetches_off", "fetches_on"] +
                   [f"pg_{m}_s" for m in modes] + [f"pg_{m}_timeout" for m in modes])
        for q in qs:
            w.writerow([q, f"{med(q, OFF):.3f}", f"{med(q, ON):.3f}", f"{100 * (med(q, ON) / med(q, OFF) - 1):.1f}",
                        fb[q][OFF]["1"]["fetches"], fb[q][ON]["1"]["fetches"]] +
                       ["" if pgmed(q, m)[0] is None else f"{pgmed(q, m)[0]:.3f}" for m in modes] +
                       [int(pgmed(q, m)[1]) for m in modes])
    print("\nwritten", out)
