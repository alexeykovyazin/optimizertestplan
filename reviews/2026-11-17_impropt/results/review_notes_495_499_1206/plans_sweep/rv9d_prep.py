"""rv9d_prep.py --out <csv> - prepares every query of the full DSB lists (exp_dsball_dsb-s1.json and
exp_dsball_dsb-s2.json) on the build that runs now and writes its plans. Nothing is executed."""
import argparse
import csv
import json
import os
import sys
sys.path.insert(0, r"E:\bench\harness")
import fbenv
fbenv.HOST_PORT = "localhost:3056"

ap = argparse.ArgumentParser()
ap.add_argument("--out", required=True)
ap.add_argument("--db", default="E:/fbdata/impropt_work/DSB_SF1_FB5.FDB")
ap.add_argument("--queries", default=r"E:\bench\queries_hu")
args = ap.parse_args()

keeper = fbenv.connect_fb(args.db)
n = 0
with open(args.out, "w", newline="", encoding="utf-8") as f:
    w = csv.writer(f)
    w.writerow(["qid", "suite", "status", "prepare_ms", "plan", "dplan", "error"])
    for suite in ("dsb-s1", "dsb-s2"):
        exp = json.load(open(r"E:\fbdata\exp_dsball_%s.json" % suite, encoding="utf-8"))
        for qid in sorted(exp):
            sql = open(os.path.join(args.queries, suite, qid + ".sql"), encoding="utf-8").read()
            p = fbenv.prepare_with_watchdog(args.db, sql, 60)
            status = "timeout" if p["timed_out"] else ("error" if p["error"] else "ok")
            w.writerow([qid, suite, status, round(p["prepare_ms"], 1) if p["prepare_ms"] else "",
                        p["plan"] or "", p["detailed_plan"] or "", (p["error"] or "")[:300]])
            f.flush()
            n += 1
print("prepared", n, flush=True)
