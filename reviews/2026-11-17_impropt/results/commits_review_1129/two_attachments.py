"""two_attachments.py <firebird root> <database file> - a NOT IN plan that relies on a NOT NULL constraint and the
drop of the constraint from another attachment (embedded engine, two attachments of one process).
Checks: a statement kept prepared by the client, a cached procedure of the first attachment, a new prepare."""
import os
import sys

root, db = sys.argv[1], sys.argv[2]
os.environ["FIREBIRD"] = root
os.environ["PATH"] = root + os.pathsep + os.environ["PATH"]

from firebird.driver import connect, create_database, driver_config, DatabaseError  # noqa: E402

driver_config.fb_client_library.value = os.path.join(root, "fbclient.dll")
if os.path.exists(db):
    os.remove(db)

SQL = "select count(*) from t1 where t1.k not in (select t2.k from t2)"

c0 = create_database(db, user="SYSDBA", charset="UTF8")
cur = c0.cursor()
for s in ("create table t1 (id int not null primary key, k int not null)",
          "create table t2 (k int not null)",
          "create procedure ps returns (c int) as begin "
          "select count(*) from t1 where t1.k not in (select t2.k from t2) into :c; suspend; end"):
    cur.execute(s)
    c0.commit()
for s in ("insert into t1 values (1, 1)", "insert into t1 values (2, 2)", "insert into t1 values (3, 3)",
          "insert into t2 values (1)"):
    cur.execute(s)
c0.commit()
c0.close()

c1 = connect(db, user="SYSDBA", charset="UTF8")
c2 = connect(db, user="SYSDBA", charset="UTF8")
k1 = c1.cursor()
k1.execute("select rdb$config_name, rdb$config_value from rdb$config "
           "where rdb$config_name in ('SubQueryConversion', 'UseIntegrityConstraints') order by 1")
print("config:", [(n.strip(), v.strip()) for n, v in k1.fetchall()])

ps = k1.prepare(SQL)
print("plan before:", " ".join(ps.plan.split()))
k1.execute(ps)
print("X01 prepared statement, constraint is there:", k1.fetchone()[0])
k1.execute("select c from ps")
print("X02 procedure, constraint is there:", k1.fetchone()[0])
c1.commit()

k2 = c2.cursor()
k2.execute("alter table t2 alter column k drop not null")
c2.commit()
k2.execute("insert into t2 values (null)")
c2.commit()

try:
    k1.execute(ps)
    print("X03 the kept prepared statement after the drop:", k1.fetchone()[0])
except DatabaseError as e:
    print("X03 the kept prepared statement after the drop: ERROR", " / ".join(str(e).split("\n"))[:160])
c1.rollback()

k1 = c1.cursor()
k1.execute("select c from ps")
print("X04 procedure of the first attachment after the drop:", k1.fetchone()[0])
ps2 = k1.prepare(SQL)
print("plan after:", " ".join(ps2.plan.split()))
k1.execute(ps2)
print("X05 the statement prepared again:", k1.fetchone()[0])
k1.execute(SQL + " ")
print("X06 a new statement text:", k1.fetchone()[0])
c1.commit()
c1.close()
c2.close()
os.remove(db)
