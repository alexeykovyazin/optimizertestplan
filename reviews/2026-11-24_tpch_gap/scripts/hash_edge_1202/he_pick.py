r"""he_pick.py <results dir> - picks the queries for the timing of the hash edges (note 4.80).

Input: heall_<group>_b.csv (JoinOrderHashEdges = false) and heall_<group>_l.csv (true), written by lj_scan.py.
A query is picked when its detailed plan differs (the row estimates are not compared). Every DSB 072 query is
picked always. Output: E:\fbdata\he_exp_<suite>.json, one file per suite, in the format of tg_ab3.py.
"""
import csv
import json
import os
import re
import sys

csv.field_size_limit(10**9)
d = sys.argv[1]
LIMIT = 40  # the changed queries of one suite that are timed


def load(path):
    return {(r["suite"], r["qid"]): r for r in csv.DictReader(open(path, encoding="utf-8", errors="replace"))}


def norm(p):
    p = re.sub(r"\(rows=[^)]*\)", "", p)
    p = re.sub(r"record length: \d+", "record length", p)
    return "\n".join(l.rstrip() for l in p.splitlines())


picked = {}
for group in ("main", "horses"):
    fb, fl = (os.path.join(d, "heall_%s_%s.csv" % (group, t)) for t in ("b", "l"))
    if not (os.path.exists(fb) and os.path.exists(fl)):
        print("no files for", group)
        continue
    b, l = load(fb), load(fl)
    changed = 0
    for k in sorted(set(b) & set(l)):
        differs = norm(b[k]["dplan"]) != norm(l[k]["dplan"])
        changed += differs
        if differs or (k[0].startswith("dsb") and "_072_" in k[1]):
            picked.setdefault(k[0], []).append((k[1], differs))
    print("%s: queries=%d plan differs=%d errors off/on=%d/%d" % (
        group, len(set(b) & set(l)), changed, sum(1 for r in b.values() if r["error"]),
        sum(1 for r in l.values() if r["error"])))

for f in os.listdir(r"E:\fbdata"):
    if f.startswith("he_exp_") and f.endswith(".json"):
        os.remove(os.path.join(r"E:\fbdata", f))

for suite, items in sorted(picked.items()):
    diff = [q for q, x in items if x]
    same = [q for q, x in items if not x]
    use = same + diff[:LIMIT]
    print("%s: picked=%d (plan differs %d, timed %d): %s" % (suite, len(items), len(diff), len(use), " ".join(diff)))
    exp = {q: {"suite": suite, "checksum": None, "rows": None, "median_ms": 0, "timed_out": False} for q in use}
    json.dump(exp, open(r"E:\fbdata\he_exp_%s.json" % suite, "w"), indent=0)
