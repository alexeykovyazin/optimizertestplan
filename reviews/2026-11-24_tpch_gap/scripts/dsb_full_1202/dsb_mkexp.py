r"""dsb_mkexp.py - the list of every query of the suites dsb-s1 and dsb-s2 for tg_ab3.py:
E:\fbdata\exp_dsball_<suite>.json (no reference values: every query gets a warm-up and the measured runs)."""
import json
import os

for suite in ("dsb-s1", "dsb-s2"):
    d = os.path.join(r"E:\bench\queries_hu", suite)
    exp = {f[:-4]: {"suite": suite, "checksum": None, "rows": None, "median_ms": 0, "timed_out": False}
           for f in sorted(os.listdir(d)) if f.endswith(".sql")}
    json.dump(exp, open(r"E:\fbdata\exp_dsball_%s.json" % suite, "w"), indent=0)
    print(suite, len(exp), "queries")
