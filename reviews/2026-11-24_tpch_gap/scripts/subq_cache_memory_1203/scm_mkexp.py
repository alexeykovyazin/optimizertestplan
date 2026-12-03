r"""scm_mkexp.py - the list of queries of the first part of the job scm.cmd for tg_ab3.py: E:\fbdata\exp_scmab.json
(the templates 001, 030, 032, 081 and 092, whose sub-queries use the cache of the results, and six control queries
of the suite dsb-s1, from E:\fbdata\exp_dsball_dsb-s1.json)."""
import json
import re

TEMPLATES = ("dsb_001", "dsb_030", "dsb_032", "dsb_081", "dsb_092")
CONTROL = "dsb_084_02 dsb_101_01 dsb_013_spj_04 dsb_094_02 dsb_023_01 dsb_054_01".split()

src = json.load(open(r"E:\fbdata\exp_dsball_dsb-s1.json"))
exp = {q: v for q, v in src.items() if re.sub(r"_\d\d$", "", q) in TEMPLATES or q in CONTROL}
json.dump(exp, open(r"E:\fbdata\exp_scmab.json", "w"), indent=0)
print(len(exp), "queries:", " ".join(sorted(exp)))
