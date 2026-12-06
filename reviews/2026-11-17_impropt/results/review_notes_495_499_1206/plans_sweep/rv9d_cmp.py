"""rv9d_cmp.py <dir> [-v] - compares the plans of the prepare-only passes of three builds (rv9d_prep_*.csv and
rv9d2_prep_*.csv): the explain text without the row estimates and costs, and the legacy plan."""
import collections
import csv
import difflib
import glob
import os
import re
import sys

csv.field_size_limit(10 ** 8)
d = {}
for fn in glob.glob(os.path.join(sys.argv[1], "rv9d*_prep_*.csv")):
    b = os.path.basename(fn)[:-4].split("_")[-1]
    for r in csv.DictReader(open(fn, encoding="utf-8", newline="")):
        d[(r["suite"], r["qid"], b)] = r


def shape(s):
    return re.sub(r"\((rows|cost)=[^)]*\)", "", s)


keys = sorted(set(k[:2] for k in d))
print("%-16s %7s %6s | %-22s | %-22s" % ("suite", "queries", "not ok", "before -> tip", "tip -> fixed"))
print("%-16s %7s %6s | %6s %7s %7s | %6s %7s %7s" % ("", "", "", "shape", "legacy", "text", "shape", "legacy", "text"))
changed = []
for suite in sorted(set(k[0] for k in keys)):
    ks = [k for k in keys if k[0] == suite]
    notok = sum(d[k + (b,)]["status"] != "ok" for k in ks for b in ("rv9p", "rv9h", "rv9f"))
    row = []
    for a, b in (("rv9p", "rv9h"), ("rv9h", "rv9f")):
        sh = [k for k in ks if shape(d[k + (a,)]["dplan"]) != shape(d[k + (b,)]["dplan"])]
        lg = [k for k in ks if d[k + (a,)]["plan"] != d[k + (b,)]["plan"]]
        tx = [k for k in ks if d[k + (a,)]["dplan"] != d[k + (b,)]["dplan"]]
        row += [len(sh), len(lg), len(tx)]
        changed += [(k, a, b) for k in sh]
    print("%-16s %7d %6d | %6d %7d %7d | %6d %7d %7d" % ((suite, len(ks), notok) + tuple(row)))
for k, a, b in changed:
    print("changed:", k[0], k[1], a, "->", b)
    if "-v" in sys.argv:
        for l in difflib.unified_diff(shape(d[k + (a,)]["dplan"]).splitlines(),
                                      shape(d[k + (b,)]["dplan"]).splitlines(), lineterm="", n=0):
            print("   ", l[:170])
