"""pagecopy_review_cases.py <firebird root> <database made by pagecopy_demo.py> [runs]
Cases from the review of the data page copy (PR IBSurgeon/hqbird#132). Run it with FB_PAGE_COPY=0 and without it.
  ins   - INSERT INTO child2 SELECT * FROM child (the reader stream and own writes into another table)
  loop  - a cursor over CHILD, one UPDATE of PARENT per record (PSQL)
  rcv   - READ COMMITTED RECORD_VERSION (needs ReadConsistency = 0): full scan and index range of CHILD,
          join of PARENT to the small table GRP (one data page, read 500 000 times by its key),
          alone and while another connection changes PARENT and commits all the time
Prints the best time of [runs] runs and the page fetches of one run."""
import os
import sys
import threading
import time

sys.path.insert(0, os.environ.get("PAGECOPY_SCRIPTS", "."))
import pagecopy_mt_common as c

root, db = sys.argv[1], sys.argv[2]
runs = int(sys.argv[3]) if len(sys.argv) > 3 else 3
drv = c.init(root)
tag = c.build_tag()


def fetches(con):
    """Page fetches of this connection (the database counter also has the fetches of other connections)."""
    con.begin(c.tpb("SN"))
    cur = con.cursor()
    cur.execute("select io.mon$page_fetches from mon$io_stats io join mon$attachments a "
                "on a.mon$stat_id = io.mon$stat_id where a.mon$attachment_id = current_connection")
    n = cur.fetchone()[0]
    cur.close()
    con.commit()
    return n


def measure(con, code, sql, fetch=True, rollback=True):
    best, f = None, None
    for i in range(runs):
        f0 = fetches(con)
        con.begin(c.tpb(code))
        cur = con.cursor()
        t0 = time.perf_counter()
        cur.execute(sql)
        res = cur.fetchall() if fetch else None
        t = time.perf_counter() - t0
        cur.close()
        if rollback:
            con.rollback()
        else:
            con.commit()
        f = fetches(con) - f0
        best = t if best is None else min(best, t)
    return best, f, res


def show(name, r):
    print("%-28s copy %-3s  %7.3f s  %10d fetches  %s" % (name, tag, r[0], r[1], r[2] if r[2] else ""), flush=True)


con = c.connect(db)
cur = con.cursor()
cur.execute("select count(*) from rdb$relations where rdb$relation_name = 'CHILD2'")
if cur.fetchone()[0] == 0:
    con.execute_immediate("create table child2 (id integer, parent_id integer, line integer, qty integer, "
                          "price bigint, note varchar(40))")
    con.execute_immediate("create table grp (id integer not null primary key, name varchar(20))")
    con.commit()
    con.execute_immediate("execute block as declare i integer = 0; begin while (i < 100) do begin "
                          "insert into grp values (:i, 'group ' || :i); i = i + 1; end end")
con.commit()

show("ins (snapshot)", measure(con, "SN", "insert into child2 select * from child where id <= 1000000", fetch=False))
show("loop (snapshot)", measure(con, "SN", """execute block as declare i integer; begin
  for select parent_id from child where id <= 200000 and line = 1 into :i do
    update parent set amount = amount + 0 where id = :i; end""", fetch=False))

SCAN = "select count(*), sum(qty) from child"
RANGE = "select count(*), sum(qty) from child where id between 1 and 1500000"
JOIN = "select count(*), sum(char_length(g.name)) from parent p left join grp g on g.id = p.grp"
show("scan (snapshot)", measure(con, "SN", SCAN))
try:
    show("scan (rcv, alone)", measure(con, "RCV", SCAN))
    show("range (rcv, alone)", measure(con, "RCV", RANGE))
    show("join (rcv, alone)", measure(con, "RCV", JOIN))
    stop = threading.Event()
    commits = [0]

    def committer():
        w = c.connect(db)
        while not stop.is_set():
            w.begin(c.tpb("SN"))
            w.execute_immediate("update parent set amount = amount + 0 where id = %d" % (commits[0] % 500000 + 1))
            w.commit()
            commits[0] += 1
        w.close()

    th = threading.Thread(target=committer)
    th.start()
    time.sleep(0.5)
    n0, t0 = commits[0], time.perf_counter()
    show("scan (rcv, commits)", measure(con, "RCV", SCAN))
    show("range (rcv, commits)", measure(con, "RCV", RANGE))
    show("join (rcv, commits)", measure(con, "RCV", JOIN))
    rate = (commits[0] - n0) / (time.perf_counter() - t0)
    stop.set()
    th.join()
    print("commits of the other connection: %.0f per second" % rate)
except Exception as exc:
    print("rcv cases skipped:", str(exc).splitlines()[0])
con.close()
