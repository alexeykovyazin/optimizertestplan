r"""sjr_mkexp.py - the list of queries of the first part of the job sjr.cmd for tg_ab3.py: E:\fbdata\exp_sjab.json
(the template 094 and five control queries from E:\fbdata\exp_dsball_dsb-s1.json and exp_dsball_dsb-s2.json)."""
import json

CONTROL = "dsb_084_02 dsb_101_01 dsb_013_spj_04 dsb_001_05 dsb_081_02".split()

src = {}
for suite in ("dsb-s1", "dsb-s2"):
    src.update(json.load(open(r"E:\fbdata\exp_dsball_%s.json" % suite)))
exp = {q: v for q, v in src.items() if q.startswith("dsb_094_") or q in CONTROL}
json.dump(exp, open(r"E:\fbdata\exp_sjab.json", "w"), indent=0)
print(len(exp), "queries:", " ".join(sorted(exp)))
