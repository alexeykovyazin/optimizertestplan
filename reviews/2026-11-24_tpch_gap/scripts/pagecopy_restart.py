"""pagecopy_restart.py <firebird root> <database of pagecopy_demo.py> - the data page copy and the restart of
a statement in a READ COMMITTED READ CONSISTENCY transaction (update conflict).

A statement updates 4 records of the table TGT; for every record a subquery makes a full scan of CHILD
(2 000 000 records, a read-only stream that may use the page copy). Two statements: the subquery is in the
SET clause, the subquery is in the WHERE clause.
Case "no conflict": nobody else changes TGT.
Case "conflict": a second connection changes record 3 of TGT before the statement starts and commits 2 seconds
later. The statement waits at record 3, sees the update conflict and is restarted by the engine.

Prints for each case: how many times the BEFORE UPDATE trigger of TGT fired (4 = no restart), the page fetches
of the statement and the new values. Run with FB_PAGE_COPY=0 (old way) and without it (page copy): the values
must be equal. The updated table TGT never uses the page copy. The subquery does not use it between the
moment when the conflict is found and the restart (the request reads the latest committed state then); the
restarted statement has a new statement snapshot and uses new copies."""
import os
import sys
import threading
import time

root, dbfile = sys.argv[1], sys.argv[2]
os.environ["FIREBIRD"] = root
os.environ["PATH"] = root + os.pathsep + os.environ["PATH"]

from firebird.driver import connect, driver_config, tpb, Isolation, DbInfoCode  # noqa: E402

driver_config.fb_client_library.value = os.path.join(root, "fbclient.dll" if os.name == "nt" else "lib/libfbclient.so")
con = connect(dbfile, user="SYSDBA")
cur = con.cursor()
cur.execute("select count(*) from rdb$relations where rdb$relation_name = 'TGT'")
if cur.fetchone()[0] == 0:
    cur.execute("create table tgt (id integer not null primary key, v bigint)")
    cur.execute("""create trigger tgt_bu for tgt before update as
begin
  rdb$set_context('USER_SESSION', 'FIRES', coalesce(cast(rdb$get_context('USER_SESSION', 'FIRES') as integer), 0) + 1);
end""")
    con.commit()
con.close()

STATEMENTS = [
    ("subquery in SET", "update tgt t set t.v = (select count(*) from child c where c.qty + 0 > t.id)"),
    ("subquery in WHERE", "update tgt t set t.v = t.v + 1 where (select count(*) from child c where c.qty + 0 > t.id) > 0"),
]

for name, UPDATE, conflict in [(n, u, c) for n, u in STATEMENTS for c in (False, True)]:
    a = connect(dbfile, user="SYSDBA")
    b = connect(dbfile, user="SYSDBA")
    a.main_transaction.default_tpb = tpb(Isolation.READ_COMMITTED_READ_CONSISTENCY)
    b.main_transaction.default_tpb = tpb(Isolation.READ_COMMITTED_READ_CONSISTENCY)
    bc = b.cursor()
    bc.execute("delete from tgt")
    bc.execute("insert into tgt select row_number() over (), 0 from rdb$types rows 4")
    b.commit()
    ac = a.cursor()
    ac.execute("select count(*) from child")      # the pages of CHILD are in the page cache now
    ac.fetchall()
    ac.execute("select rdb$set_context('USER_SESSION', 'FIRES', 0) from rdb$database")
    ac.fetchall()
    a.commit()
    if conflict:
        bc.execute("update tgt set v = -1 where id = 3")

        def release():
            time.sleep(2)
            b.commit()
        th = threading.Thread(target=release)
        th.start()
    before = a.info.get_info(DbInfoCode.FETCHES)
    ac.execute(UPDATE)
    fetches = a.info.get_info(DbInfoCode.FETCHES) - before
    ac.execute("select rdb$get_context('USER_SESSION', 'FIRES') from rdb$database")
    fires = ac.fetchone()[0]
    ac.execute("select v from tgt order by id")
    values = [r[0] for r in ac.fetchall()]
    a.commit()
    if conflict:
        th.join()
    print("%-18s %-12s trigger fired %s times, fetches %9d, values %s" % (name + ",", "conflict:" if conflict else "no conflict:", fires, fetches, values))
    a.close()
    b.close()
sys.stdout.flush()
os._exit(0)
