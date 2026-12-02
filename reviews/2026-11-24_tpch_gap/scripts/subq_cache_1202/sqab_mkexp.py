r"""sqab_mkexp.py - the list of queries of the job sqab.cmd for tg_ab3.py: E:\fbdata\exp_sqab.json
(a subset of E:\fbdata\exp_dsball_dsb-s1.json)."""
import json

NAMES = """dsb_084_02 dsb_085_05 dsb_050_02 dsb_083_05 dsb_039_01_1 dsb_040_02 dsb_101_01 dsb_101_05
dsb_099_spj_03 dsb_025_spj_02 dsb_013_spj_04 dsb_064_03 dsb_075_01 dsb_065_01 dsb_099_01""".split()

src = json.load(open(r"E:\fbdata\exp_dsball_dsb-s1.json"))
exp = {q: src[q] for q in NAMES}
json.dump(exp, open(r"E:\fbdata\exp_sqab.json", "w"), indent=0)
print(len(exp), "queries")
