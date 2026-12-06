"""rv9d_prep2.py --out <csv> --db <database> --queries <root> --suites a,b - prepares every .sql file of the
suite folders on the build that runs now and writes its plans (appends to the csv). Nothing is executed."""
import argparse
import csv
import glob
import os
import sys
sys.path.insert(0, r"E:\bench\harness")
import fbenv
fbenv.HOST_PORT = "localhost:3056"

ap = argparse.ArgumentParser()
ap.add_argument("--out", required=True)
ap.add_argument("--db", required=True)
ap.add_argument("--queries", required=True)
ap.add_argument("--suites", required=True)
args = ap.parse_args()

keeper = fbenv.connect_fb(args.db)
n = 0
new = not os.path.isfile(args.out)
with open(args.out, "a", newline="", encoding="utf-8") as f:
    w = csv.writer(f)
    if new:
        w.writerow(["qid", "suite", "status", "prepare_ms", "plan", "dplan", "error"])
    for suite in args.suites.split(","):
        for path in sorted(glob.glob(os.path.join(args.queries, suite, "*.sql"))):
            qid = os.path.splitext(os.path.basename(path))[0]
            sql = open(path, encoding="utf-8").read()
            p = fbenv.prepare_with_watchdog(args.db, sql, 60)
            status = "timeout" if p["timed_out"] else ("error" if p["error"] else "ok")
            w.writerow([qid, suite, status, round(p["prepare_ms"], 1) if p["prepare_ms"] else "",
                        p["plan"] or "", p["detailed_plan"] or "", (p["error"] or "")[:300]])
            f.flush()
            n += 1
print("prepared", n, args.suites, flush=True)
