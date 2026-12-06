"""rv9_mkexp.py - makes the query lists of the job rv9: exp_rv9_q22.json (the query 22, with a warm-up) and
exp_rv9_slow.json (the queries 17 and 20, no warm-up)."""
import json

entry = {"suite": "tpch", "checksum": None, "rows": None, "median_ms": 0}
json.dump({"tpch_22": dict(entry, timed_out=False)},
          open("E:/fbdata/exp_rv9_q22.json", "w", encoding="utf-8"))
json.dump({q: dict(entry, timed_out=True) for q in ("tpch_17", "tpch_20")},
          open("E:/fbdata/exp_rv9_slow.json", "w", encoding="utf-8"))
print("exp rv9 made")
