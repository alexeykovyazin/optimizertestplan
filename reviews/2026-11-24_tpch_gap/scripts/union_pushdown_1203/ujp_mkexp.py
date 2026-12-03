r"""ujp_mkexp.py - the list of queries of the first part of the job ujp.cmd for tg_ab3.py: E:\fbdata\exp_ujpab.json
(the template 054 and six control queries of the suite dsb-s1, from E:\fbdata\exp_dsball_dsb-s1.json)."""
import json
import re

TEMPLATES = ("dsb_054",)
CONTROL = "dsb_084_02 dsb_101_01 dsb_013_spj_04 dsb_094_02 dsb_023_01 dsb_027_spj_02".split()

src = json.load(open(r"E:\fbdata\exp_dsball_dsb-s1.json"))
exp = {q: v for q, v in src.items() if re.sub(r"_\d\d$", "", q) in TEMPLATES or q in CONTROL}
json.dump(exp, open(r"E:\fbdata\exp_ujpab.json", "w"), indent=0)
print(len(exp), "queries:", " ".join(sorted(exp)))
