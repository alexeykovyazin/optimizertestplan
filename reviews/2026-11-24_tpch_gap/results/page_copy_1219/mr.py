"""mr.py <out csv> <build tag> <round> - several connections read one table at the same time.

For N in 1, 2, 4, 8: N threads, each with its own connection, run the same query REPS times
(after one warm-up run each). All threads start every run together. The CSV gets one line per
query and N: average, minimum and maximum time of one execution, and the result check."""
import csv
import sys
import threading
import time

sys.path.insert(0, r"E:\bench\harness")
import fbenv  # noqa: E402

fbenv.HOST_PORT = "localhost:3056"
DB = r"E:/fbdata/impropt_work/TPCH_SF1_FB5.FDB"
REPS = 3
QUERIES = [
    ("scan", "select count(*), sum(l_extendedprice * l_discount) from lineitem "
             "where l_shipdate >= date '1994-01-01' and l_shipdate < date '1995-01-01' "
             "and l_discount between 0.05 and 0.07 and l_quantity < 24"),
    ("index", "select count(*), sum(l_quantity) from lineitem where l_orderkey between 1 and 2000000 "
              "plan (lineitem index (lineitem_pk))"),
]
out, tag, rnd = sys.argv[1], sys.argv[2], sys.argv[3]
rows_out = []

for qname, sql in QUERIES:
    for n in (1, 2, 4, 8):
        cons = [fbenv.connect_fb(DB) for _ in range(n)]
        times, results, errors = [], set(), []
        lock = threading.Lock()
        barrier = threading.Barrier(n)

        def work(con):
            try:
                cur = con.cursor()
                for rep in range(REPS + 1):
                    barrier.wait()
                    t0 = time.perf_counter()
                    cur.execute(sql)
                    res = cur.fetchall()
                    dt = time.perf_counter() - t0
                    con.commit()
                    with lock:
                        results.add(repr(res))
                        if rep:             # run 0 is the warm-up
                            times.append(dt)
            except Exception as e:      # noqa: BLE001
                with lock:
                    errors.append(repr(e)[:200])
                barrier.abort()

        threads = [threading.Thread(target=work, args=(c,)) for c in cons]
        t0 = time.perf_counter()
        for t in threads:
            t.start()
        for t in threads:
            t.join()
        wall = time.perf_counter() - t0
        for c in cons:
            try:
                c.close()
            except Exception:           # noqa: BLE001
                pass
        row = [tag, rnd, qname, n, len(times),
               round(1000 * sum(times) / len(times), 1) if times else "",
               round(1000 * min(times), 1) if times else "", round(1000 * max(times), 1) if times else "",
               round(1000 * wall, 1), len(results), sorted(results)[0] if results else "", "; ".join(errors)]
        rows_out.append(row)
        print(row, flush=True)

with open(out, "w", newline="", encoding="utf-8") as f:
    w = csv.writer(f)
    w.writerow(["build", "round", "query", "connections", "runs", "avg_ms", "min_ms", "max_ms", "wall_ms",
                "different_results", "result", "errors"])
    w.writerows(rows_out)
