"""lj_plandiff.py <dir> <prefix> - compares the plans of two scans (lj_scan.py): <prefix>_<group>_b.csv is the
base, <prefix>_<group>_l.csv is the latest build. The detailed plans are compared without the row estimates.
Prints the counts per suite and the queries whose plan differs."""
import csv
import os
import re
import sys

csv.field_size_limit(10**9)
d, prefix = sys.argv[1], sys.argv[2]


def load(path):
    return {(r["suite"], r["qid"]): r for r in csv.DictReader(open(path, encoding="utf-8", errors="replace"))}


def norm(p):
    p = re.sub(r"\(rows=[^)]*\)", "", p)
    p = re.sub(r"record length: \d+", "record length", p)
    return "\n".join(l.rstrip() for l in p.splitlines())


def shape(p):
    """The join nodes of a detailed plan, in order."""
    return [l.strip().split("(rows")[0].strip() for l in p.splitlines()
            if re.search(r"Join|Table \"|Aggregate|Sort|Filter|Record Buffer", l)]


total = 0
for group in ("main", "horses"):
    fb, fl = (os.path.join(d, "%s_%s_%s.csv" % (prefix, group, t)) for t in ("b", "l"))
    if not (os.path.exists(fb) and os.path.exists(fl)):
        print("no files for", group)
        continue
    b, l = load(fb), load(fl)
    per = {}
    for k in sorted(set(b) | set(l)):
        s = per.setdefault(k[0], dict(n=0, outer=0, diff=0, old=0, errb=0, errl=0, ids=[]))
        s["n"] += 1
        rb, rl = b.get(k), l.get(k)
        if not rb or not rl:
            continue
        s["outer"] += int(rb["outer"] or 0)
        s["errb"] += 1 if rb["error"] else 0
        s["errl"] += 1 if rl["error"] else 0
        if norm(rb["dplan"]) != norm(rl["dplan"]):
            s["diff"] += 1
            s["old"] += 1 if rb["plan"] != rl["plan"] else 0
            s["ids"].append((k[1], rb["outer"], rb["plan"] != rl["plan"]))
    for suite, s in per.items():
        total += s["diff"]
        print("%-16s queries=%d with_outer_join=%d plan_differs=%d (legacy plan differs=%d) errors base/latest=%d/%d"
              % (suite, s["n"], s["outer"], s["diff"], s["old"], s["errb"], s["errl"]))
        for q, outer, old in s["ids"]:
            print("    %s outer=%s legacy_plan_differs=%s" % (q, outer, old))
print("total with a different plan:", total)
if len(sys.argv) > 3:
    # the plans of one query: <suite> <qid>
    suite, qid = sys.argv[3], sys.argv[4]
    for group in ("main", "horses"):
        for t in ("b", "l"):
            f = os.path.join(d, "%s_%s_%s.csv" % (prefix, group, t))
            if os.path.exists(f):
                r = load(f).get((suite, qid))
                if r:
                    print("=====", t, r["plan"][:600])
                    print(norm(r["dplan"])[:6000])
