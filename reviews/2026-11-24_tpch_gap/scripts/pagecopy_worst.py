"""pagecopy_worst.py <firebird root> <database file> - the price of the data page copy when it does not help
(branch feature/singlepageread, see PAGE-REFETCH-STUDY-2026-12-19.md).

Prints the time of a full scan in the cases where every record goes the slow way (own not committed versions,
back versions for an old snapshot, garbage collection) and where the copy is not made (few records on a page).
Then the same for reads by index: a loop that changes a record after every record it reads (the copy is lost
every time), a lookup that is opened once per record, an index order that does not follow the table order.
The last part is for READ COMMITTED without READ CONSISTENCY (set ReadConsistency = 0 in firebird.conf, else the
transaction is a READ CONSISTENCY one): the copy is dropped at every commit in the database, so a second
connection commits as fast as it can while the reader works.
Run it with FB_PAGE_COPY=0 (old way) and without it (page copy) and compare the times."""
import os
import subprocess
import sys
import threading
import time

root, dbfile = sys.argv[1], sys.argv[2]
os.environ["FIREBIRD"] = root
os.environ["PATH"] = root + os.pathsep + os.environ["PATH"]

from firebird.driver import connect, driver_config, tpb, Isolation  # noqa: E402

driver_config.fb_client_library.value = os.path.join(root, "fbclient.dll")
if os.path.exists(dbfile):
    os.remove(dbfile)
subprocess.run([os.path.join(root, "isql.exe"), "-q", "-user", "SYSDBA"], text=True, check=True,
               input="create database '%s' page_size 8192 default character set none;\n" % dbfile)

N = 1000000
con = connect(dbfile, user="SYSDBA")
cur = con.cursor()
cur.execute("create table w (id integer not null, v bigint, pad varchar(40))")
cur.execute("create table wide (id integer not null, v bigint, pad varchar(1800))")
cur.execute("create table k (id integer not null, r integer, v bigint, pad varchar(40), "
            "constraint k_pk primary key (id))")
cur.execute("create table u (id integer, v bigint)")
con.commit()
cur.execute("""execute block as
declare i integer = 1;
begin
  while (i <= %d) do
  begin
    insert into w (id, v, pad) values (:i, 1, 'p' || :i);
    i = i + 1;
  end
end""" % N)
cur.execute("""execute block as
declare i integer = 1;
begin
  while (i <= 100000) do
  begin
    insert into wide (id, v, pad) values (:i, 1, rpad('', 1800, uuid_to_char(gen_uuid())));
    i = i + 1;
  end
end""")
K = 200000
cur.execute("""execute block as
declare i integer = 1;
begin
  insert into u (id, v) values (1, 0);
  while (i <= %d) do
  begin
    insert into k (id, r, v, pad) values (:i, mod(:i * 7919, %d), 1, 'p' || :i);
    i = i + 1;
  end
end""" % (K, K))
con.commit()
cur.execute("create index k_r on k (r)")
con.commit()


def scan(c, sql, n=3):
    best, rows = None, None
    for _ in range(n):
        t = time.perf_counter()
        c.execute(sql)
        rows = c.fetchall()
        t = time.perf_counter() - t
        best = t if best is None else min(best, t)
    return "%.3f s %s" % (best, rows)


def block(source, body):
    return """execute block returns (c integer, s bigint) as
declare i integer; declare x bigint;
begin
  c = 0; s = 0;
  %s
  begin
    %s
    c = c + 1; s = s + x;
  end
  suspend;
end""" % (source, body)


WRITE = "update u set v = v + 1;"
FOR_SCAN = "for select id, v from w where id <= %d into :i, :x do" % K
FOR_RANGE = "for select id, v from k where id between 1 and %d plan (k index (k_pk)) into :i, :x do" % K
LOOKUP = "i = 0; while (i < %d) do" % K
LOOKUP_BODY = "i = i + 1; select v from k where id = :i into :x;"
print("scan, loop                  |", scan(cur, block(FOR_SCAN, "")))
print("scan, loop, own write       |", scan(cur, block(FOR_SCAN, WRITE)))
print("index range                 |", scan(cur, "select count(*), sum(v) from k where id between 1 and %d "
                                              "plan (k index (k_pk))" % K))
print("index range, loop           |", scan(cur, block(FOR_RANGE, "")))
print("index range, loop, own write|", scan(cur, block(FOR_RANGE, WRITE)))
print("index lookup loop           |", scan(cur, block(LOOKUP, LOOKUP_BODY)))
print("index lookup loop, own write|", scan(cur, block(LOOKUP, LOOKUP_BODY + " " + WRITE)))
print("index order, random pages   |", scan(cur, "select count(*), sum(v) from (select v from k "
                                              "plan (k order k_r) order by r)"))
con.commit()

SUM = "select count(*), sum(v) from w"
print("clean, committed            |", scan(cur, SUM))
print("wide records, no copy       |", scan(cur, "select count(*), sum(v) from wide"))
con.commit()

old = connect(dbfile, user="SYSDBA")
ocur = old.cursor()
ocur.execute("select count(*) from w")
ocur.fetchall()

cur.execute("update w set v = v + 1")
print("own not committed versions  |", scan(cur, SUM))
con.commit()
print("back version, old snapshot  |", scan(ocur, SUM))
print("new version, new snapshot   |", scan(cur, SUM))
con.commit()
old.commit()
old.close()
print("garbage collection scan     |", scan(cur, SUM, 1))
con.commit()
print("after garbage collection    |", scan(cur, SUM))
con.commit()

cur.execute("delete from w where mod(id, 2) = 0")
con.commit()
print("half deleted, first scan    |", scan(cur, SUM, 1))
con.commit()
print("half deleted, next scans    |", scan(cur, SUM))
con.commit()
con.close()

# ------------------------------------------------- READ COMMITTED without READ CONSISTENCY, commits of others
subprocess.run([os.path.join(root, "gfix.exe"), "-user", "SYSDBA", "-write", "async", dbfile], check=True)
RANGE = "select count(*), sum(v) from k where id between 1 and %d plan (k index (k_pk))" % K
rc = connect(dbfile, user="SYSDBA")
rc.main_transaction.default_tpb = tpb(Isolation.READ_COMMITTED_RECORD_VERSION)
rcur = rc.cursor()
print("read committed, scan        |", scan(rcur, SUM, 5))
print("read committed, index range |", scan(rcur, RANGE, 5))
rc.commit()

stop = threading.Event()
commits = [0]


def committer():
    c = connect(dbfile, user="SYSDBA")
    k = c.cursor()
    while not stop.is_set():
        k.execute("update u set v = v + 1")
        c.commit()
        commits[0] += 1
    c.close()


th = threading.Thread(target=committer)
t0 = time.perf_counter()
th.start()
print("the same, with commits: scan|", scan(rcur, SUM, 5))
print("the same, with commits: idx |", scan(rcur, RANGE, 5))
rc.commit()
stop.set()
th.join()
print("commits of the other connection per second: %d" % (commits[0] / (time.perf_counter() - t0)))
rc.close()
