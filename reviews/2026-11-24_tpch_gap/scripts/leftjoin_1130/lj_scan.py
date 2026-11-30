r"""lj_scan.py <tag> <group> <out prefix> - prepares every query of the suites of a group and stores its plans.

group "main": TPC-H, JCC-H (2), DSB (2), CEB, JOB, JOB-light - the config of the TPC-H runs;
group "horses": the suite horses-fdb - it runs with the config of its own.
Output: E:\results\<out prefix>_<group>_<tag>.csv (suite, qid, outer, prepare_ms, plan, dplan, error);
"outer" is 1 when the text of the query holds an outer join.
"""
import csv
import os
import re
import sys

sys.path.insert(0, r"E:\bench\harness")
import fbenv

fbenv.HOST_PORT = "localhost:3056"

W = "E:/fbdata/impropt_work/"
GROUPS = {
    "main": [
        ("tpch", r"E:\bench\queries_hu", W + "TPCH_SF1_FB5.FDB"),
        ("jcch-norm", r"E:\bench\queries_hu", W + "JCCH_SF1_FB5.FDB"),
        ("jcch-skew", r"E:\bench\queries_hu", W + "JCCH_SF1_FB5.FDB"),
        ("dsb-s1", r"E:\bench\queries_hu", W + "DSB_SF1_FB5.FDB"),
        ("dsb-s2", r"E:\bench\queries_hu", W + "DSB_SF1_FB5.FDB"),
        ("ceb-imdb-regen", r"E:\bench\queries", W + "imdb_xs.fdb"),
        ("job", r"E:\bench\queries", W + "imdb_xs.fdb"),
        ("job-light", r"E:\bench\queries", W + "imdb_xs.fdb"),
    ],
    "horses": [
        ("horses-fdb", r"E:\bench\queries", W + "horses.fdb"),
    ],
}
OUTER = re.compile(r"\b(LEFT|RIGHT|FULL)\s+(OUTER\s+)?JOIN\b", re.I)


def has_outer(sql: str) -> bool:
    t = re.sub(r"--[^\n]*", " ", sql)
    t = re.sub(r"/\*.*?\*/", " ", t, flags=re.S)
    t = re.sub(r"'(?:[^']|'')*'", "''", t)
    return bool(OUTER.search(t))


def main() -> None:
    tag, group, prefix = sys.argv[1], sys.argv[2], sys.argv[3]
    out = r"E:\results\%s_%s_%s.csv" % (prefix, group, tag)
    n = 0
    with open(out, "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(["suite", "qid", "outer", "prepare_ms", "plan", "dplan", "error"])
        for suite, root, db in GROUPS[group]:
            d = os.path.join(root, suite)
            for name in sorted(os.listdir(d)):
                if not name.endswith(".sql"):
                    continue
                sql = open(os.path.join(d, name), encoding="utf-8").read()
                p = fbenv.prepare_with_watchdog(db, sql, 120)
                w.writerow([suite, name[:-4], 1 if has_outer(sql) else 0,
                            round(p["prepare_ms"], 1) if p.get("prepare_ms") else "",
                            p.get("plan") or "", p.get("detailed_plan") or "",
                            "timeout" if p.get("timed_out") else (str(p.get("error") or "")[:300])])
                f.flush()
                n += 1
    print("scan %s %s done: %d queries" % (group, tag, n), flush=True)
    os._exit(0)


if __name__ == "__main__":
    main()
