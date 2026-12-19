"""pagecopy_test.py <firebird root> <database file> [stress seconds] - a local check of the data page copy
of a sequential read-only stream (branch feature/singlepageread, see PAGE-REFETCH-STUDY-2026-12-19.md).

Part A: one connection changes the table that its own cursor reads (PSQL loops, INSERT ... SELECT, MERGE,
        savepoint undo).
Part B: a reader keeps a cursor open while a second connection changes, deletes and inserts records on the
        same data pages (committed and not committed), for three isolation modes.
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

from firebird.driver import connect, driver_config, tpb, Isolation, TraLockResolution  # noqa: E402

driver_config.fb_client_library.value = os.path.join(root, "fbclient.dll")
if os.path.exists(dbfile):
    os.remove(dbfile)

subprocess.run([os.path.join(root, "isql.exe"), "-q", "-user", "SYSDBA"], text=True, check=True,
               input="create database '%s' page_size 8192 default character set utf8;\n" % dbfile)

N = 20000
con = connect(dbfile, user="SYSDBA", charset="UTF8")
cur = con.cursor()
cur.execute("create table t (id integer not null, grp integer, val bigint, pad varchar(60), "
            "constraint t_pk primary key (id))")
cur.execute("create exception e1 'e1'")
con.commit()
cur.execute("""execute block as
declare i integer = 1;
begin
  while (i <= %d) do
  begin
    insert into t (id, grp, val, pad) values (:i, mod(:i, 10), 1000, 'p' || :i);
    i = i + 1;
  end
end""" % N)
con.commit()

STATE = "select count(*), sum(val), sum(id), sum(grp), sum(hash(pad)) from t"


def state(c):
    c.execute(STATE)
    return c.fetchall()


# ---------------------------------------------------------------------------------------------- part A
CASES = [
    ("update next", """execute block returns (cnt integer, s bigint) as
declare id integer; declare v bigint;
begin
  cnt = 0; s = 0;
  for select id, val from t into :id, :v do
  begin
    update t set val = val + 1000000 where id = :id + 1;
    cnt = cnt + 1; s = s + v;
  end
  suspend;
end"""),
    ("update far", """execute block returns (cnt integer, s bigint) as
declare id integer; declare v bigint;
begin
  cnt = 0; s = 0;
  for select id, val from t into :id, :v do
  begin
    if (mod(id, 7) = 0) then update t set val = val + 7 where id = :id + 700;
    cnt = cnt + 1; s = s + v;
  end
  suspend;
end"""),
    ("delete ahead", """execute block returns (cnt integer, s bigint) as
declare id integer; declare v bigint;
begin
  cnt = 0; s = 0;
  for select id, val from t into :id, :v do
  begin
    if (mod(id, 3) = 0) then delete from t where id = :id + 2;
    cnt = cnt + 1; s = s + v + id;
  end
  suspend;
end"""),
    ("insert in loop", """execute block returns (cnt integer, s bigint) as
declare id integer; declare v bigint;
begin
  cnt = 0; s = 0;
  for select id, val from t into :id, :v do
  begin
    if (mod(id, 50) = 0 and id < 100000) then
      insert into t (id, grp, val, pad) values (:id + 100000, 1, 5, 'new');
    cnt = cnt + 1; s = s + v;
  end
  suspend;
end"""),
    ("insert select", "insert into t (id, grp, val, pad) select id + 200000, grp, val + 1, pad from t"),
    ("update current of", """execute block returns (cnt integer, s bigint) as
declare id integer; declare v bigint;
begin
  cnt = 0; s = 0;
  for select id, val from t into :id, :v as cursor c do
  begin
    update t set val = val + 3 where current of c;
    if (mod(id, 5) = 0) then update t set val = val + 11 where id = :id + 1;
    cnt = cnt + 1; s = s + v;
  end
  suspend;
end"""),
    ("explicit cursor", """execute block returns (cnt integer, s bigint) as
declare id integer; declare v bigint;
declare c cursor for (select id, val from t);
begin
  cnt = 0; s = 0;
  open c;
  fetch c into :id, :v;
  while (row_count > 0) do
  begin
    if (mod(id, 4) = 0) then update t set val = val + 13 where id = :id + 1;
    if (mod(id, 9) = 0) then delete from t where id = :id + 3;
    cnt = cnt + 1; s = s + v;
    fetch c into :id, :v;
  end
  close c;
  suspend;
end"""),
    ("savepoint undo", """execute block returns (cnt integer, s bigint) as
declare id integer; declare v bigint;
begin
  cnt = 0; s = 0;
  for select id, val from t into :id, :v do
  begin
    begin
      update t set val = val + 5 where id = :id + 1;
      if (mod(id, 4) = 0) then exception e1;
    when any do
      begin
      end
    end
    cnt = cnt + 1; s = s + v;
  end
  suspend;
end"""),
    ("subquery same table", "update t set val = (select sum(t2.val) from t t2 where t2.grp = t.grp) "
                           "where t.id <= 40"),
    ("merge", "merge into t using (select id, val from t where id < 15000) s on t.id = s.id + 1 "
              "when matched then update set val = t.val + s.val"),
    ("nested scans", """execute block returns (cnt integer, s bigint) as
declare id integer; declare v bigint; declare v2 bigint;
begin
  cnt = 0; s = 0;
  for select id, val from t where id <= 60 into :id, :v do
  begin
    update t set val = val + 1 where id = :id + 30;
    select sum(val) from t where id <= 200 into :v2;
    cnt = cnt + 1; s = s + v + v2;
  end
  suspend;
end"""),
]

for pass_no in (1, 2):
    for name, sql in CASES:
        cur.execute(sql)
        rows = cur.fetchall() if cur.description else None
        print("A%d | %-20s | %s | %s" % (pass_no, name, rows, state(cur)))
        if pass_no == 1:
            con.rollback()      # dead versions stay for the next cases
        else:
            con.commit()
    if pass_no == 2:
        # put the table back
        cur.execute("delete from t")
        con.commit()
        cur.execute("""execute block as
declare i integer = 1;
begin
  while (i <= %d) do
  begin
    insert into t (id, grp, val, pad) values (:i, mod(:i, 10), 1000, 'p' || :i);
    i = i + 1;
  end
end""" % N)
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

wcon = connect(dbfile, user="SYSDBA", charset="UTF8")
wcur = wcon.cursor()


def rest(rcur, got):
    rows = got + rcur.fetchall()
    d = dict(rows)
    return len(rows), sum(v for _, v in rows), [d.get(i) for i in PICK]


for mode, mode_tpb in MODES:
    rcon = connect(dbfile, user="SYSDBA", charset="UTF8")
    rcon.main_transaction.default_tpb = mode_tpb

    # committed changes while the cursor is open
    rcur = rcon.cursor()
    rcur.execute("select id, val from t")
    got = rcur.fetchmany(30)
    wcur.execute("update t set val = -1 where id in (40, 41, 5000)")
    wcur.execute("delete from t where id in (45, 5001)")
    wcur.execute("insert into t (id, grp, val, pad) values (-5, 0, 77, 'ins')")
    wcon.commit()
    got += rcur.fetchmany(5)
    wcur.execute("update t set val = -2 where id in (46, 120, 19999)")
    wcur.execute("insert into t (id, grp, val, pad) values (-6, 0, 78, 'ins')")
    wcon.commit()
    print("B | %-32s | committed     |" % mode, rest(rcur, got))
    rcur.execute(STATE)
    print("B | %-32s | same tx state |" % mode, rcur.fetchall())
    rcon.commit()

    # not committed changes, then rollback
    rcur.execute("select id, val from t")
    got = rcur.fetchmany(30)
    wcur.execute("update t set val = -3 where id in (12, 41, 5000)")
    wcur.execute("delete from t where id = 46")
    got += rcur.fetchmany(40)
    wcon.rollback()
    print("B | %-32s | not committed |" % mode, rest(rcur, got))
    rcon.commit()

    # put the records back
    wcur.execute("update t set val = 1000 where id in (40, 41, 5000, 46, 120, 19999)")
    wcur.execute("delete from t where id in (-5, -6)")
    wcur.execute("insert into t (id, grp, val, pad) values (45, 5, 1000, 'p45')")
    wcur.execute("insert into t (id, grp, val, pad) values (5001, 1, 1000, 'p5001')")
    wcon.commit()
    rcur.execute(STATE)
    print("B | %-32s | restored      |" % mode, rcur.fetchall())
    rcon.commit()

    # every record changes and commits while the cursor is open: a cursor that reads the latest
    # committed state (READ COMMITTED without READ CONSISTENCY) must see all the other records changed
    rcur.execute("select id, val from t")
    got = rcur.fetchmany(30)
    wcur.execute("update t set val = -4")
    wcon.commit()
    rows = got + rcur.fetchall()
    print("B | %-32s | all changed   |" % mode, len(rows), sum(1 for _, v in rows if v == -4))
    rcon.commit()
    wcur.execute("update t set val = 1000")
    wcon.commit()
    rcur.execute(STATE)
    print("B | %-32s | restored 2    |" % mode, rcur.fetchall())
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


def reader(mode_tpb, sql):
    c = connect(dbfile, user="SYSDBA", charset="UTF8")
    c.main_transaction.default_tpb = mode_tpb
    k = c.cursor()
    while time.time() < stop:
        k.execute(sql)
        row = k.fetchone()
        c.commit()
        with lock:
            done["reads"] += 1
            if row[0] != count0 or row[1] != total:
                bad.append((sql[:40], row))
    c.close()


SUMS = ["select count(*), sum(val) from t",
        "select count(pad), sum(val) from t where pad starting with 'p'",
        "select count(*), sum(val) from t where grp + 0 >= 0"]
threads = [threading.Thread(target=writer, args=(i + 1,)) for i in range(3)]
for i in range(6):
    threads.append(threading.Thread(target=reader, args=(MODES[i % 2][1], SUMS[i % 3])))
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
