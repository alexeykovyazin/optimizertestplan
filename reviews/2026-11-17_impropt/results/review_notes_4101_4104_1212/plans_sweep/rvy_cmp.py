"""rvy_cmp.py <dir> [-v] - compares the plans of the prepare-only passes under the settings off, te, sj, all
(rvy1_prep_<setting>.csv): the explain text without the row estimates and costs."""
import collections, csv, glob, os, re, sys
csv.field_size_limit(10 ** 8)
d = {}
for fn in glob.glob(os.path.join(sys.argv[1], "rvy1_prep_*.csv")):
    b = os.path.basename(fn)[:-4].split("_")[-1]
    for r in csv.DictReader(open(fn, encoding="utf-8", newline="")):
        d[(r["suite"], r["qid"], b)] = r
shape = lambda s: re.sub(r"\((rows|cost)=[^)]*\)", "", s)
keys = sorted(set(k[:2] for k in d))
print("%-16s %7s | %6s %6s %6s | %s" % ("suite", "queries", "te", "sj", "all", "not ok (off/te/sj/all)"))
ch = collections.defaultdict(list)
for suite in sorted(set(k[0] for k in keys)):
    ks = [k for k in keys if k[0] == suite]
    row = []
    for b in ("te", "sj", "all"):
        c = [k for k in ks if shape(d[k + ("off",)]["dplan"]) != shape(d[k + (b,)]["dplan"])]
        row.append(len(c)); ch[b] += c
    bad = ["/".join(str(sum(d[k + (b,)]["status"] != "ok" for k in ks)) for b in ("off", "te", "sj", "all"))]
    print("%-16s %7d | %6d %6d %6d | %s" % ((suite, len(ks)) + tuple(row) + tuple(bad)))
for b in ("te", "sj", "all"):
    print("changed under", b, ":", " ".join("%s/%s" % k for k in ch[b]))
for k in keys:
    for b in ("te", "sj", "all"):
        if d[k + (b,)]["status"] != "ok":
            print("NOT OK", k, b, d[k + (b,)]["status"], d[k + (b,)]["error"][:200])
import json
json.dump({b: ch[b] for b in ch}, open(os.path.join(sys.argv[1], "changed.json"), "w"))
