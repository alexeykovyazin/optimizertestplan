import csv, sys, re, statistics, math
def load(p):
    return {(r["suite"], r["query"]): r for r in csv.DictReader(open(p, encoding="utf-8"))}
new = {b: load("d_%s/table.csv" % b) for b in ("r15d", "p129")}
old = load("old/table_1202.csv")
slow = ("dsb_032_", "dsb_081_", "dsb_092_")
def f(x):
    try: return float(x)
    except: return None
for label, filt in (("all", lambda k: True), ("without 032/081/092", lambda k: not k[1].startswith(slow)), ("only 032/081/092", lambda k: k[1].startswith(slow))):
    ks = [k for k in new["p129"] if filt(k)]
    both = [k for k in ks if all(f(new[b][k]["fb_s"]) is not None for b in new) and f(new["p129"][k]["pg_s"]) is not None]
    pg = sum(f(new["p129"][k]["pg_s"]) for k in both)
    r = sum(f(new["r15d"][k]["fb_s"]) for k in both); p = sum(f(new["p129"][k]["fb_s"]) for k in both)
    rat = [f(new["p129"][k]["fb_s"]) / max(f(new["p129"][k]["pg_s"]), 0.001) for k in both]
    ob = [k for k in both if k in old and f(old[k]["pg_s"]) is not None]
    opg = sum(f(old[k]["pg_s"]) for k in ob); npg = sum(f(new["p129"][k]["pg_s"]) for k in ob)
    obf = [k for k in ob if f(old[k]["fb_s"]) is not None]
    print("%-22s n=%d pg %.1f  r15d %.1f  p129 %.1f  median fb/pg %.2f geo %.2f | pg 02.12 %.1f vs 17.12 %.1f (n=%d); fb 02.12 n=%d %.1f vs p129 %.1f" % (
        label, len(both), pg, r, p, statistics.median(rat), math.exp(sum(map(math.log, rat))/len(rat)), opg, npg, len(ob),
        len(obf), sum(f(old[k]["fb_s"]) for k in obf), sum(f(new["p129"][k]["fb_s"]) for k in obf)))
# templates 032 081 092 in detail
for t in slow:
    ks = sorted(k for k in new["p129"] if k[1].startswith(t))
    print(t, "pg", [new["p129"][k]["pg_s"] or new["p129"][k]["pg_status"] for k in ks][:10])
    print(t, "fb", [new["p129"][k]["fb_s"] for k in ks][:10])
