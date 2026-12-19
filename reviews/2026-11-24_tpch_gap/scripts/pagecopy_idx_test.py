"""pagecopy_idx_test.py <firebird root> <database file> [stress seconds] - a local check of the data page copy
for reads by record number: index range (bitmap), index order (navigation), inner stream of a join,
a lookup that is opened many times (branch feature/singlepageread, see PAGE-REFETCH-STUDY-2026-12-19.md).

Part A: one connection changes the table that its own index cursor reads.
Part B: a reader keeps an index cursor open, or runs one prepared statement several times in one
        transaction, while a second connection changes records on the same data pages.
Part C: threads move amounts between records and move records; readers check that the sum is constant.

Parts A and B print results. Run the script with FB_PAGE_COPY=0 (old way) and without it (page copy):
the two outputs must be equal. Part C prints the number of wrong sums: it must be 0."""
import os
import random
import subprocess
import sys
import threading
import time

root, dbfile = sys.argv[1], sys.argv[2]
stress_seconds = float(sys.argv[3]) if len(sys.argv) > 3 else 15.0
os.environ["FIREBIRD"] = root
os.environ["PATH"] = root + os.pathsep + os.environ["PATH"]

from firebird.driver import connect, driver_config, tpb, Isolation  # noqa: E402

driver_config.fb_client_library.value = os.path.join(root, "fbclient.dll")
if os.path.exists(dbfile):
    os.remove(dbfile)

subprocess.run([os.path.join(root, "isql.exe"), "-q", "-user", "SYSDBA"], text=True, check=True,
               input="create database '%s' page_size 8192 default character set utf8;\n" % dbfile)

N = 20000
FILL = """execute block as
declare i integer = 1;
begin
  while (i <= %d) do
  begin
    insert into t (id, grp, val, pad) values (:i, mod(:i, 10), 1000, 'p' || :i);
    i = i + 1;
  end
end""" % N
con = connect(dbfile, user="SYSDBA", charset="UTF8")
cur = con.cursor()
cur.execute("create table t (id integer not null, grp integer, val bigint, pad varchar(60), "
            "constraint t_pk primary key (id))")
cur.execute("create exception e1 'e1'")
con.commit()
cur.execute(FILL)
con.commit()

STATE = "select count(*), sum(val), sum(id), sum(grp), sum(hash(pad)) from t"
RANGE = "from t where id between -100 and 900000 plan (t index (t_pk))"
ORDER = "from t plan (t order t_pk) order by id"


def state(c):
    c.execute(STATE)
    return c.fetchall()


def loop(source, body):
    return """execute block returns (cnt integer, s bigint) as
declare id integer; declare v bigint;
begin
  cnt = 0; s = 0;
  for select id, val %s into :id, :v do
  begin
    %s
    cnt = cnt + 1; s = s + v + mod(id, 13);
  end
  suspend;
end""" % (source, body)


# ---------------------------------------------------------------------------------------------- part A
CASES = [
    ("range: update next", loop(RANGE, "update t set val = val + 1000000 where id = :id + 1;")),
    ("order: update next", loop(ORDER, "update t set val = val + 1000000 where id = :id + 1;")),
    ("range: update far", loop(RANGE, "if (mod(id, 7) = 0) then update t set val = val + 7 where id = :id + 700;")),
    ("range: delete ahead", loop(RANGE, "if (mod(id, 3) = 0) then delete from t where id = :id + 2;")),
    ("order: delete ahead", loop(ORDER, "if (mod(id, 3) = 0) then delete from t where id = :id + 2;")),
    ("order: insert", loop(ORDER, "if (mod(id, 50) = 0 and id < 100000) then "
                                  "insert into t (id, grp, val, pad) values (:id + 100000, 1, 5, 'new');")),
    ("range: savepoint undo", loop(RANGE, """begin
      update t set val = val + 5 where id = :id + 1;
      if (mod(id, 4) = 0) then exception e1;
    when any do
      begin
      end
    end""")),
    ("join: update inner", """execute block returns (cnt integer, s bigint) as
declare id integer; declare v bigint;
begin
  cnt = 0; s = 0;
  for select a.id, b.val from t a join t b on b.id = a.id + 1 plan join (a natural, b index (t_pk))
      into :id, :v do
  begin
    if (mod(id, 40) = 0) then update t set val = val + 9 where id = :id + 2;
    cnt = cnt + 1; s = s + v;
  end
  suspend;
end"""),
    ("lookup in a loop", """execute block returns (cnt integer, s bigint) as
declare i integer = 1; declare v bigint;
begin
  cnt = 0; s = 0;
  while (i <= 6000) do
  begin
    v = null;
    select val from t where id = :i into :v;
    if (mod(i, 150) = 0) then update t set val = val + 1 where id = :i + 1;
    if (mod(i, 400) = 0) then delete from t where id = :i + 3;
    if (v is not null) then
    begin
      cnt = cnt + 1; s = s + v;
    end
    i = i + 1;
  end
  suspend;
end"""),
    ("lookup, autonomous", """execute block returns (cnt integer, s bigint) as
declare i integer = 1; declare v bigint;
begin
  cnt = 0; s = 0;
  while (i <= 6000) do
  begin
    v = null;
    select val from t where id = :i into :v;
    if (mod(i, 200) = 0) then
      in autonomous transaction do update t set val = val + 2 where id = :i + 5;
    if (v is not null) then
    begin
      cnt = cnt + 1; s = s + v;
    end
    i = i + 1;
  end
  suspend;
end"""),
    ("range: insert select", "insert into t (id, grp, val, pad) select id + 200000, grp, val + 1, pad "
                             "from t where id between 1 and 30000 plan (t index (t_pk))"),
    ("range subquery", "update t set val = (select sum(t2.val) from t t2 where t2.id between t.id and t.id + 20) "
                       "where t.id <= 400"),
    ("range: no data", "select count(*) " + RANGE),
]

for pass_no in (1, 2):
    for name, sql in CASES:
        cur.execute(sql)
        rows = cur.fetchall() if cur.description else None
        print("A%d | %-22s | %s | %s" % (pass_no, name, rows, state(cur)))
        if pass_no == 1:
            con.rollback()      # dead versions stay for the next cases
        else:
            con.commit()
    if pass_no == 2:
        # put the table back
        cur.execute("delete from t")
        con.commit()
        cur.execute(FILL)
        con.commit()
print("A  | table |", state(cur))
con.commit()

# ---------------------------------------------------------------------------------------------- part B
MODES = [
    ("snapshot", tpb(Isolation.SNAPSHOT)),
    ("read committed read consistency", tpb(Isolation.READ_COMMITTED_READ_CONSISTENCY)),
    ("read committed record version", tpb(Isolation.READ_COMMITTED_RECORD_VERSION)),
]
PICK = (12, 40, 41, 45, 46, 120, 5000, 5001, 19999, -5, -6)
CURSORS = [("range", "select id, val " + RANGE), ("order", "select id, val " + ORDER),
           ("join", "select b.id, b.val from t a join t b on b.id = a.id plan join (a natural, b index (t_pk))")]
SUM3 = "select count(*), sum(val) from t where id between ? and ? plan (t index (t_pk))"
BLOCK3 = """execute block returns (s1 bigint, s2 bigint, s3 bigint) as
begin
  select sum(val) from t where id between 1 and 3000 plan (t index (t_pk)) into :s1;
  in autonomous transaction do update t set val = val - 1 where id in (100, 150, 2000);
  select sum(val) from t where id between 1 and 3000 plan (t index (t_pk)) into :s2;
  in autonomous transaction do update t set val = val + 1 where id in (100, 150, 2000);
  select sum(val) from t where id between 1 and 3000 plan (t index (t_pk)) into :s3;
  suspend;
end"""

wcon = connect(dbfile, user="SYSDBA", charset="UTF8")
wcur = wcon.cursor()


def rest(rcur, got):
    rows = got + rcur.fetchall()
    d = dict(rows)
    return len(rows), sum(v for _, v in rows), [d.get(i) for i in PICK]


for mode, mode_tpb in MODES:
    rcon = connect(dbfile, user="SYSDBA", charset="UTF8")
    rcon.main_transaction.default_tpb = mode_tpb
    rcur = rcon.cursor()

    for cname, csql in CURSORS:
        tag = "B | %-32s | %-5s |" % (mode, cname)

        # committed changes while the cursor is open
        rcur.execute(csql)
        got = rcur.fetchmany(30)
        wcur.execute("update t set val = -1 where id in (40, 41, 5000)")
        wcur.execute("delete from t where id in (45, 5001)")
        wcur.execute("insert into t (id, grp, val, pad) values (-5, 0, 77, 'ins')")
        wcon.commit()
        got += rcur.fetchmany(5)
        wcur.execute("update t set val = -2 where id in (46, 120, 19999)")
        wcur.execute("insert into t (id, grp, val, pad) values (-6, 0, 78, 'ins')")
        wcon.commit()
        print(tag, "committed     |", rest(rcur, got))
        rcur.execute(STATE)
        print(tag, "same tx state |", rcur.fetchall())
        rcon.commit()

        # not committed changes, then rollback
        rcur.execute(csql)
        got = rcur.fetchmany(30)
        wcur.execute("update t set val = -3 where id in (12, 41, 5000)")
        wcur.execute("delete from t where id = 46")
        got += rcur.fetchmany(40)
        wcon.rollback()
        print(tag, "not committed |", rest(rcur, got))
        rcon.commit()

        # put the records back
        wcur.execute("update t set val = 1000 where id in (40, 41, 5000, 46, 120, 19999)")
        wcur.execute("delete from t where id in (-5, -6)")
        wcur.execute("insert into t (id, grp, val, pad) values (45, 5, 1000, 'p45')")
        wcur.execute("insert into t (id, grp, val, pad) values (5001, 1, 1000, 'p5001')")
        wcon.commit()
        rcur.execute(STATE)
        print(tag, "restored      |", rcur.fetchall())
        rcon.commit()

    # one prepared statement, several runs in one transaction, committed changes between the runs
    tag = "B | %-32s |" % mode
    st = rcur.prepare(SUM3)
    res = []
    rcur.execute(st, (1, 3000))
    res.append(rcur.fetchall())
    wcur.execute("update t set val = -7 where id in (100, 150, 2000)")
    wcon.commit()
    rcur.execute(st, (1, 3000))
    res.append(rcur.fetchall())
    wcur.execute("delete from t where id in (160, 161)")
    wcon.commit()
    rcur.execute(st, (1, 3000))
    res.append(rcur.fetchall())
    wcur.execute("update t set val = 1000 where id in (100, 150, 2000)")
    wcur.execute("insert into t (id, grp, val, pad) values (160, 0, 1000, 'p160')")
    wcur.execute("insert into t (id, grp, val, pad) values (161, 1, 1000, 'p161')")
    wcon.commit()
    rcur.execute(st, (1, 3000))
    res.append(rcur.fetchall())
    print(tag, "prepared, 4 runs |", res)

    # the last run left the copy of the page of record 3000: change this record and read it alone
    res = []
    wcur.execute("update t set val = -9 where id = 3000")
    wcon.commit()
    rcur.execute(st, (3000, 3000))
    res.append(rcur.fetchall())
    wcur.execute("update t set val = 1000 where id = 3000")
    wcon.commit()
    rcur.execute(st, (2990, 3000))
    res.append(rcur.fetchall())
    print(tag, "same page again  |", res)
    rcon.commit()
    st.free()

    # one statement, three sums, changes of an autonomous transaction between them
    rcur.execute(BLOCK3)
    print(tag, "block, 3 sums    |", rcur.fetchall())
    rcon.commit()
    rcur.execute(STATE)
    print(tag, "restored         |", rcur.fetchall())
    rcon.commit()
    rcon.close()
wcon.close()

# ---------------------------------------------------------------------------------------------- part C
cur.execute("select count(*), sum(val) from t")
count0, total = cur.fetchone()
con.commit()
stop = time.time() + stress_seconds
bad = []
done = {"moves": 0, "reads": 0, "conflicts": 0}
lock = threading.Lock()


def writer(seed):
    rnd = random.Random(seed)
    c = connect(dbfile, user="SYSDBA", charset="UTF8")
    k = c.cursor()
    next_id = 1000000 * seed
    while time.time() < stop:
        try:
            a, b, d = rnd.randint(1, N), rnd.randint(1, N), rnd.randint(1, 50)
            what = rnd.random()
            if what < 0.7:
                k.execute("update t set val = val - ? where id = ?", (d, a))
                n1 = k.affected_rows
                k.execute("update t set val = val + ? where id = ?", (d, b))
                if n1 != 1 or k.affected_rows != 1:     # a record was moved away: keep the sum
                    c.rollback()
                    continue
            elif what < 0.9:
                # move a record: delete it and insert it with a new key
                k.execute("select val, grp from t where id = ?", (a,))
                row = k.fetchone()
                if row:
                    next_id += 1
                    k.execute("delete from t where id = ?", (a,))
                    if k.affected_rows != 1:
                        c.rollback()
                        continue
                    k.execute("insert into t (id, grp, val, pad) values (?, ?, ?, 'pm')", (next_id, row[1], row[0]))
            else:
                k.execute("update t set val = val + 1 where grp = ? and id < ?", (rnd.randint(0, 9), a))
                c.rollback()
                continue
            if rnd.random() < 0.1:
                c.rollback()
            else:
                c.commit()
            with lock:
                done["moves"] += 1
        except Exception:
            c.rollback()
            with lock:
                done["conflicts"] += 1
    c.close()


def reader(mode_tpb, sql, runs_per_tx):
    c = connect(dbfile, user="SYSDBA", charset="UTF8")
    c.main_transaction.default_tpb = mode_tpb
    k = c.cursor()
    st = k.prepare(sql)         # one prepared statement for all runs: its page copy lives between the runs
    while time.time() < stop:
        for _ in range(runs_per_tx):
            k.execute(st)
            row = k.fetchone()
            with lock:
                done["reads"] += 1
                if row[0] != count0 or row[1] != total:
                    bad.append((sql[:50], row))
        c.commit()
    st.free()
    c.close()


SUMS = ["select count(*), sum(val) from t where id between -2000000000 and 2000000000 plan (t index (t_pk))",
        "select count(*), sum(val) from (select id, val from t plan (t order t_pk) order by id)",
        "select count(*), sum(b.val) from t a join t b on b.id = a.id plan join (a natural, b index (t_pk))"]
threads = [threading.Thread(target=writer, args=(i + 1,)) for i in range(3)]
for i in range(6):
    threads.append(threading.Thread(target=reader, args=(MODES[i % 2][1], SUMS[i % 3], 1 + i % 3)))
for th in threads:
    th.start()
for th in threads:
    th.join()
print("C | writer transactions > 0: %s | reads > 0: %s | wrong sums: %d %s" %
      (done["moves"] > 0, done["reads"] > 0, len(bad), bad[:3]))
print("C info (differs between runs):", done, file=sys.stderr)

cur.execute("select count(*), sum(val) from t")
print("C | final |", cur.fetchall() == [(count0, total)])
con.commit()
con.close()

r = subprocess.run([os.path.join(root, "gfix.exe"), "-v", "-full", "-user", "SYSDBA", dbfile],
                   capture_output=True, text=True)
print("gfix validate rc", r.returncode, "|", (r.stdout + r.stderr).strip()[:300])
