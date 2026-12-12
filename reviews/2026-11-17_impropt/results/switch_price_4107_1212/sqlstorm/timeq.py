"""timeq.py <root> <alias> <rounds> q1.sql,q2.sql ... - runs the queries, prints the time and the row count."""
import os, sys, time, hashlib
sys.path.insert(0, 'E:/Projects_Big/sqlstorm-fb/firebird')
import run_queries
root, alias, rounds, qs = sys.argv[1], sys.argv[2], int(sys.argv[3]), sys.argv[4].split(',')
con = run_queries.fb_open(root, alias, int(os.environ.get("TQ_TIMEOUT", "120")))
for q in qs:
    sql = open('E:/Projects_Big/sqlstorm-fb/queries_fb_all/' + q, encoding='utf-8').read().strip().rstrip(';')
    ts = []
    for r in range(rounds):
        cur = con.cursor()
        t = time.perf_counter()
        try:
            cur.execute(sql)
            rows = cur.fetchall()
            ts.append(time.perf_counter() - t)
            h = hashlib.md5(repr(sorted(map(repr, rows))).encode()).hexdigest()[:8]
            n = len(rows)
        except Exception as e:
            ts.append(time.perf_counter() - t); n = -1; h = str(e)[:60].replace('\n', ' ')
        cur.close(); con.commit()
    print(q, 'rows', n, h, 'times', ' '.join('%.2f' % x for x in ts), flush=True)
con.close()
os._exit(0)
