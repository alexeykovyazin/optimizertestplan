r"""hes_mkexp.py - the list of queries of the first part of the job hes.cmd for tg_ab3.py: E:\fbdata\exp_hesab.json
(the templates 023, 027 spj, 054, 059 and four control queries of the suite dsb-s1, from
E:\fbdata\exp_dsball_dsb-s1.json)."""
import json
import re

TEMPLATES = ("dsb_023", "dsb_027_spj", "dsb_054", "dsb_059")
CONTROL = "dsb_084_02 dsb_101_01 dsb_013_spj_04 dsb_094_02".split()

src = json.load(open(r"E:\fbdata\exp_dsball_dsb-s1.json"))
exp = {q: v for q, v in src.items() if re.sub(r"_\d\d$", "", q) in TEMPLATES or q in CONTROL}
json.dump(exp, open(r"E:\fbdata\exp_hesab.json", "w"), indent=0)
print(len(exp), "queries:", " ".join(sorted(exp)))
