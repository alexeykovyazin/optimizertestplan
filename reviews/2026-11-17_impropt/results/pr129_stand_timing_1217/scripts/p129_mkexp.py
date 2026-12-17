"""p129_mkexp.py - query lists for tg_ab3.py: every query of the catalog suites, no expected result."""
import json, os
SUITES = {r"E:\bench\queries_hu": ["tpch", "jcch-norm", "jcch-skew", "dsb-s1", "dsb-s2"],
          r"E:\bench\queries": ["job", "job-light", "job-complex", "ceb-imdb-regen", "scale", "synthetic",
                                "stats-ceb", "stats-ceb-single", "stats-ceb-subplans"]}
for root, suites in SUITES.items():
    for s in suites:
        names = sorted(f[:-4] for f in os.listdir(os.path.join(root, s)) if f.endswith(".sql"))
        exp = {q: {"suite": s, "checksum": None, "rows": None, "median_ms": 0, "timed_out": False} for q in names}
        json.dump(exp, open(r"E:\fbdata\exp_p129_%s.json" % s, "w"), indent=0)
        print(s, len(exp))
