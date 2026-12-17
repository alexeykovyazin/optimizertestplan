r"""pg1217.py prep | sum - PostgreSQL side of the job pg1217.cmd (TPC-H SF1 part).

prep: E:\results\pg1217\tpch\sql\
      - pe_tpch_NN.sql: the plan scripts from E:\pgdumps\tpchref\pe_tpch_NN.sql, EXPLAIN (ANALYZE, BUFFERS,
        FORMAT JSON) with a 300 s limit; queries 17 and 20 get a plain EXPLAIN (FORMAT JSON);
      - q_tpch_17.sql, q_tpch_20.sql: the timing scripts with a 300 s limit in place of 1800 s.
sum:  reads the "Time:" lines of the timing runs, writes E:\results\pg1217\tpch_times.csv.
"""
import csv, glob, os, re, sys

SRC = r"E:\pgdumps\tpchref"
R = r"E:\results\pg1217\tpch"
OLD = "EXPLAIN (ANALYZE, FORMAT JSON, TIMING OFF)"


def prep():
    for f in sorted(glob.glob(os.path.join(SRC, "pe_tpch_*.sql"))):
        name = os.path.basename(f)
        txt = open(f, encoding="utf-8").read()
        if OLD not in txt:
            print("no EXPLAIN marker:", name)
            continue
        slow = name in ("pe_tpch_17.sql", "pe_tpch_20.sql")
        txt = txt.replace(OLD, "EXPLAIN (FORMAT JSON)" if slow else "EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON)")
        txt = re.sub(r"SET statement_timeout = '\d+s';", "SET statement_timeout = '300s';", txt)
        open(os.path.join(R, "sql", name), "w", encoding="utf-8", newline="\n").write(txt)
    for q in ("17", "20"):
        txt = open(os.path.join(SRC, "q_tpch_%s.sql" % q), encoding="utf-8").read()
        txt = re.sub(r"SET statement_timeout = '\d+s';", "SET statement_timeout = '300s';", txt)
        open(os.path.join(R, "sql", "q_tpch_%s.sql" % q), "w", encoding="utf-8", newline="\n").write(txt)
    print("prep done")


def summary():
    time_re = re.compile(r"^Time: ([\d.,]+) ms")
    rows = []
    for d in sorted(glob.glob(os.path.join(R, "*_r*"))):
        mode, rnd = os.path.basename(d).rsplit("_r", 1)
        for f in sorted(glob.glob(os.path.join(d, "q_tpch_*.csv"))):
            qid = os.path.basename(f)[2:-4]
            times, nrows = [], 0
            for ln in open(f, encoding="utf-8", errors="replace"):
                m = time_re.match(ln)
                if m:
                    times.append(float(m.group(1).replace(",", ".")))
                elif ln.strip():
                    nrows += 1
            err = open(f[:-4] + ".err", encoding="utf-8", errors="replace").read().strip()
            for ln in err.splitlines():
                m = time_re.match(ln)
                if m:
                    times.append(float(m.group(1).replace(",", ".")))
            ms = None
            if times:
                ms = times[1] if qid == "tpch_15" and len(times) >= 2 else times[-1]
            bad = [ln for ln in err.splitlines() if "ERROR" in ln]
            rows.append([qid, mode, rnd, ms, nrows, bad[0][:200] if bad else ""])
    with open(os.path.join(os.path.dirname(R), "tpch_times.csv"), "w", newline="", encoding="utf-8") as out:
        w = csv.writer(out)
        w.writerow(["qid", "mode", "round", "ms", "rows", "error"])
        w.writerows(rows)
    print("sum done:", len(rows))


if __name__ == "__main__":
    prep() if sys.argv[1] == "prep" else summary()
