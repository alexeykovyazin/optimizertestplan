"""rvy2_mkexp.py - the query lists of the job rvy2 for tg_ab3.py: ten DSB queries whose plan changes under
TableExpressionJoinByCost or SpecialJoinOrderByCost (subsets of exp_dsball_dsb-s1.json and exp_dsball_dsb-s2.json)."""
import json

NAMES = {
    "dsb-s1": "dsb_010_01 dsb_010_03 dsb_023_01 dsb_023_03 dsb_064_01 dsb_064_03".split(),
    "dsb-s2": "dsb_010_02 dsb_058_01 dsb_058_05 dsb_064_02".split(),
}
for suite, names in NAMES.items():
    src = json.load(open(r"E:\fbdata\exp_dsball_%s.json" % suite))
    exp = {q: src[q] for q in names}
    json.dump(exp, open(r"E:\fbdata\exp_rvy2_%s.json" % suite, "w"), indent=0)
    print(suite, len(exp), "queries")
