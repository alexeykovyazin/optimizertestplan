"""Writes E:\fbdata\exp_p129_synthetic.json with the first 100 queries (in the run order of tg_ab3.py);
the full list stays in exp_p129_synthetic_full.json."""
import json, os, shutil
src = r"E:\fbdata\exp_p129_synthetic.json"
full = r"E:\fbdata\exp_p129_synthetic_full.json"
if not os.path.exists(full):
    shutil.copy(src, full)
e = json.load(open(full, encoding="utf-8"))
keep = sorted(e, key=lambda q: (e[q]["suite"], q))[:100]
json.dump({q: e[q] for q in keep}, open(src, "w", encoding="utf-8"))
print("kept", len(keep), "of", len(e), keep[0], keep[-1])
