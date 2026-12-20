"""pagecopy_mt_12_restart.py <root> <db file> [key=value ...] - MT-12 of PAGE-COPY-MT-TEST-PLAN-2026-12-20.md:
statement restart and WITH LOCK with many threads.

TGT(id, grp, cnt) 10 000 records, GRP = MOD(id, 100) never changes. SRC(sid, id, grp) does not change: each SRC
group (MOD(sid, 500)) names about 400 random TGT ids, the groups overlap. Threads (READ COMMITTED READ
CONSISTENCY, WAIT) run in a loop, each statement adds 1 to CNT of every record of one group:
  src_in    UPDATE TGT SET cnt = cnt + 1 WHERE id IN (SELECT id FROM SRC WHERE grp = :g)
  self_in   UPDATE TGT t SET cnt = cnt + 1 WHERE t.id IN (SELECT id FROM TGT WHERE grp = :g)
  merge     MERGE INTO TGT USING (SELECT DISTINCT id FROM SRC WHERE grp = :g) ... UPDATE
  del_ins   FOR SELECT ... WITH LOCK, DELETE and INSERT of the same record with CNT + 1
  with_lock SELECT ... WHERE id IN (SELECT id FROM TGT WHERE grp = :g) WITH LOCK, then UPDATE of each record
Oracle: affected rows of each statement = the size of its group (known before the test); at the end
SUM(cnt) = the sum of the group sizes of all committed statements. The BEFORE UPDATE trigger counts its runs:
runs - committed updates = the restarts and rolled back work (reported). O6.
Options: seconds, threads, rows, src_rows, page_size, seed, create."""
import random
import sys
import threading
import time

import pagecopy_mt_common as mt

root, db, opt = mt.parse_args(sys.argv, {"seconds": 60.0, "threads": 8, "rows": 10000, "src_rows": 200000,
                                         "page_size": 8192, "seed": 1, "create": 1})
mt.init(root)
rep = mt.Report("MT-12", opt)
if opt["create"]:
    mt.create_db(db, opt["page_size"])
con = mt.connect(db)
cur = con.cursor()
if opt["create"]:
    cur.execute("create table tgt (id integer not null, grp integer not null, cnt bigint, "
                "constraint tgt_pk primary key (id))")
    cur.execute("create index tgt_grp on tgt (grp)")
    cur.execute("create table src (sid integer not null, id integer, grp integer, constraint src_pk primary key (sid))")
    cur.execute("create index src_grp on src (grp)")
    cur.execute("create sequence g_fires")
    cur.execute("create trigger tgt_bu for tgt before update as begin new.cnt = new.cnt; "
                "rdb$set_context('USER_TRANSACTION', 'x', gen_id(g_fires, 1)); end")
    con.commit()
    cur.execute("""execute block as declare i integer = 0;
    begin
      while (i < %d) do begin insert into tgt values (:i, mod(:i, 100), 0); i = i + 1; end
    end""" % opt["rows"])
    cur.execute("""execute block as declare i integer = 0;
    begin
      while (i < %d) do
      begin insert into src values (:i, mod(:i * 7907 + (:i / 500) * 23757, %d), mod(:i, 500)); i = i + 1; end
    end""" % (opt["src_rows"], opt["rows"]))
    con.commit()
cur.execute("select grp, count(distinct id) from src group by grp")
SRC_SIZE = dict(cur.fetchall())
cur.execute("select grp, count(*) from tgt group by grp")
TGT_SIZE = dict(cur.fetchall())
cur.execute("select sum(cnt) from tgt")
SUM0 = cur.fetchone()[0] or 0
cur.execute("select gen_id(g_fires, 0) from rdb$database")
FIRES0 = cur.fetchone()[0]
con.commit()
stats0 = mt.page_copy_stats(cur)
con.commit()
STOP = mt.stop_time(opt["seconds"])
added = [0]
updated_rows = [0]
lock = threading.Lock()

STMTS = {
    "src_in": ("update tgt set cnt = cnt + 1 where id in (select id from src where grp = ?)", SRC_SIZE, 500, True),
    "self_in": ("update tgt t set cnt = cnt + 1 where t.id in (select id from tgt where grp = ?)", TGT_SIZE, 100, True),
    "merge": ("""execute block (g integer = ?) returns (n integer) as begin
      merge into tgt t using (select distinct id from src where grp = :g) s on t.id = s.id
        when matched then update set cnt = t.cnt + 1;
      n = row_count; suspend; end""", SRC_SIZE, 500, False),
    "del_ins": ("""execute block (g integer = ?) returns (n integer) as
      declare i integer; declare gg integer; declare c bigint;
    begin n = 0;
      for select id, grp, cnt from tgt where grp = :g with lock into :i, :gg, :c do
      begin delete from tgt where id = :i; insert into tgt values (:i, :gg, :c + 1); n = n + 1; end
      suspend; end""", TGT_SIZE, 100, False),
    "with_lock": ("""execute block (g integer = ?) returns (n integer) as declare i integer;
    begin n = 0;
      for select id from tgt where id in (select id from tgt where grp = :g) with lock into :i do
      begin update tgt set cnt = cnt + 1 where id = :i; n = n + 1; end
      suspend; end""", TGT_SIZE, 100, False),
}


def worker(seed):
    rnd = random.Random(seed)
    c = mt.connect(db)
    c.main_transaction.default_tpb = mt.tpb("RCC")
    k = c.cursor()
    names = list(STMTS)
    while time.time() < STOP:
        name = rnd.choice(names)
        sql, sizes, ngrp, dml = STMTS[name]
        g = rnd.randrange(ngrp)
        try:
            k.execute(sql, (g,))
            n = k.affected_rows if dml else k.fetchone()[0]
            if n != sizes[g]:
                rep.violation("affected rows", (name, g, n, sizes[g]))
            c.commit()
            with lock:
                added[0] += sizes[g]
                if name != "del_ins":
                    updated_rows[0] += sizes[g]
            rep.count("ok_" + name)
        except Exception as exc:         # noqa: BLE001
            if not mt.is_expected_error(exc):
                rep.violation("error " + name, exc)
            rep.count("err_" + name)
            if c.main_transaction.is_active():
                c.rollback()
    c.close()


plans = {}
for name, (sql, _, _, _) in STMTS.items():
    if sql.startswith("execute"):
        continue
    st = cur.prepare(sql) if hasattr(cur, "prepare") else None
    plans[name] = st.plan if st is not None else None
    if st is not None:
        st.free()
if con.main_transaction.is_active():
    con.commit()
rep.info["plans"] = plans
mt.run_threads([(mt.guarded(rep, "worker")(worker), (opt["seed"] * 1000 + i,)) for i in range(opt["threads"])])
cur.execute("select sum(cnt), count(*) from tgt")
total, count = cur.fetchone()
cur.execute("select gen_id(g_fires, 0) from rdb$database")
fires = cur.fetchone()[0] - FIRES0
con.commit()
if count != opt["rows"] or total - SUM0 != added[0]:
    rep.violation("O1 sum(cnt)", (count, total - SUM0, added[0]))
rep.info["trigger_runs"] = fires
rep.info["restarts_or_undone"] = fires - updated_rows[0]
delta = mt.stats_delta(mt.page_copy_stats(cur), stats0)
con.commit()
con.close()
rep.info["stats"] = delta
rep.finish(require={"ok_" + n: 1 for n in STMTS})
