"""pagecopy_mt_11_own_writes.py <root> <db file> [key=value ...] - MT-11 of PAGE-COPY-MT-TEST-PLAN-2026-12-20.md:
cursors and changes of the same table in one connection.

Table T: about 30 records on a page. Worker w owns the records with MOD(id, 8) = w (workers 0..3); writers
change the records with MOD(id, 8) >= 4, so every page has records of all workers and of the writers. A worker
reads and changes only its own records: its results are the same in every run (oracle O5, "exact" lines).
Each round of a worker runs these cases on a window of 400 ids, each case in its own transaction:
  PSQL, each for FOR SELECT (stable cursor, uses the copy) and DECLARE CURSOR (no copy):
    1 update ahead       the body changes the next own record (same page or the next one)
    2 current of         UPDATE ... WHERE CURRENT OF the loop cursor
    3 delete+insert      DELETE of the next own record and INSERT with the same id
    4 savepoint undo     change in a block that raises an exception (savepoint rolled back)
    5 autonomous         IN AUTONOMOUS TRANSACTION changes the next own record and commits
  After each change the body reads a window of 16 ids (one page or two) twice: a singleton SELECT SUM (a statement that keeps its
  copy between executions) and an explicit cursor (no copy). They must be equal (own writes must be seen).
  Client:
    6 second transaction  a client cursor of transaction 1 reads half of the rows, transaction 2 of the same
                          connection changes the other half and commits, then the cursor reads the rest
    7 client current of   a named client cursor, UPDATE ... WHERE CURRENT OF by another statement
    8 prepared + own DML  a prepared query keeps its copy, an UPDATE of own rows, the same query again must show
                          the change (IBatch is not in the Python driver: an UPDATE statement stands for it)
Options: seconds (the writers stop when the workers end), rounds, workers (<= 4), writers, iso, page_size, create."""
import random
import sys
import threading
import time

import pagecopy_mt_common as mt

root, db, opt = mt.parse_args(sys.argv, {"seconds": 600.0, "rounds": 20, "workers": 4, "writers": 4, "rows": 20000,
                                         "iso": ["SN", "RCC", "RCV"], "page_size": 8192, "seed": 1, "create": 1})
mt.init(root)
rep = mt.Report("MT-11", opt)
ROWS = opt["rows"]
if opt["create"]:
    mt.create_db(db, opt["page_size"])
con = mt.connect(db)
cur = con.cursor()
if opt["create"]:
    cur.execute("create table t (id integer not null, v bigint, pad varchar(250), constraint t_pk primary key (id))")
    cur.execute("create exception e_x 'x'")
    con.commit()
    cur.execute("""execute block as declare i integer = 0;
    begin
      while (i < %d) do
      begin
        insert into t values (:i, :i, lpad('', 200 + mod(:i, 30), uuid_to_char(gen_uuid())));
        i = i + 1;
      end
    end""" % ROWS)
    con.commit()
stats0 = mt.page_copy_stats(cur)
con.commit()
mt.stop_time(opt["seconds"])
workers_done = threading.Event()

WINDOW = """
      select sum(v) from t where id between :i + 1 and :i + 16 and mod(id, 8) = :w into :y1;
      y2 = 0;
      open cw;
      while (1 = 1) do
      begin
        fetch cw into :z;
        if (row_count = 0) then leave;
        y2 = y2 + z;
      end
      close cw;
      if (y1 is distinct from y2) then bad = bad + 1;
      s2 = s2 + coalesce(y1, 0);"""

BODY = {
    "update_ahead": "if (mod(i, 3) = 0) then update t set v = v + 1 where id = :i + 8;" + WINDOW,
    "current_of": "update t set v = v + 2 where current of cr;" + WINDOW,
    "delete_insert": """if (mod(i, 5) = 0) then
      begin
        delete from t where id = :i + 8;
        insert into t (id, v, pad) values (:i + 8, :i + 8, 'r');
      end""" + WINDOW,
    "savepoint_undo": """begin
        update t set v = v + 100 where id = :i + 8;""" + WINDOW + """
        exception e_x;
        when any do begin end
      end""" + WINDOW,
    "autonomous": """if (mod(i, 4) = 0) then
        in autonomous transaction do update t set v = v + 1 where id = :i + 8;""" + WINDOW,
}

HEAD = """execute block (a integer = ?, b integer = ?, w integer = ?)
  returns (n bigint, s1 bigint, s2 bigint, bad integer) as
  declare i integer; declare x bigint; declare y1 bigint; declare y2 bigint; declare z bigint;
  declare cw cursor for (select v from t where id between :i + 1 and :i + 16 and mod(id, 8) = :w);
"""
SELECT = "select id, v from t where id between :a and :b and mod(id, 8) = :w plan (t order t_pk) order by id"


def psql_case(name, kind):
    body = BODY[name]
    if kind == "for":
        return HEAD + """begin
  n = 0; s1 = 0; s2 = 0; bad = 0;
  for %s into :i, :x as cursor cr do
  begin
    n = n + 1; s1 = s1 + x;
    %s
  end
  suspend;
end""" % (SELECT, body)
    return HEAD + """  declare cr cursor for (%s);
begin
  n = 0; s1 = 0; s2 = 0; bad = 0;
  open cr;
  while (1 = 1) do
  begin
    fetch cr into :i, :x;
    if (row_count = 0) then leave;
    n = n + 1; s1 = s1 + x;
    %s
  end
  close cr;
  suspend;
end""" % (SELECT, body)


CASES = [(name, kind) for name in BODY for kind in ("for", "declare")]
SUM_REF = """execute block (a integer = ?, b integer = ?, w integer = ?) returns (c bigint, s bigint) as
  declare x bigint;
  declare cr cursor for (select v from t where id between :a and :b and mod(id, 8) = :w);
begin c = 0; s = 0; open cr;
  while (1 = 1) do begin fetch cr into :x; if (row_count = 0) then leave; c = c + 1; s = s + x; end
  close cr; suspend; end"""
Q_SUM = "select count(*), sum(v) from t where id between ? and ? and mod(id, 8) = ? plan (t index (t_pk))"
Q_ROWS = "select id, v from t where id between ? and ? and mod(id, 8) = ? plan (t order t_pk) order by id"


def safe_rollback(c):
    try:
        if c.main_transaction.is_active():
            c.rollback()
    except Exception as exc:             # noqa: BLE001
        rep.error("rollback", exc)


def worker(w):
    iso = opt["iso"][w % len(opt["iso"])]
    c = mt.connect(db)
    c.main_transaction.default_tpb = mt.tpb(iso)
    k = c.cursor()
    stmts = {case: psql_case(*case) for case in CASES}
    ksum, kref, kupd = c.cursor(), c.cursor(), c.cursor()
    for rnd in range(opt["rounds"]):
        a = (rnd * 400) % (ROWS - 500)
        b = a + 399
        for case in CASES:
            try:
                k.execute(stmts[case], (a, b, w))
                n, s1, s2, bad = k.fetchone()
                c.commit()
            except Exception as exc:     # noqa: BLE001
                rep.violation("case error %s %s" % case, exc)
                safe_rollback(c)
                continue
            if bad:
                rep.violation("own writes not seen", (w, rnd, case, iso, bad))
            rep.exact.append("w%d r%d %s/%s %s n=%s s1=%s s2=%s" % (w, rnd, case[0], case[1], iso, n, s1, s2))
            rep.count("psql_cases")
        # 6: a second transaction of the same connection
        try:
            t2 = c.transaction_manager(mt.tpb("RCC"))
            k1 = c.cursor()
            k2 = t2.cursor()
            k1.execute(Q_ROWS, (a, b, w))
            first = [k1.fetchone() for _ in range(25)]
            k2.execute("update t set v = v + 7 where id between ? and ? and mod(id, 8) = ?", (a + 200, b, w))
            t2.commit()
            rest = k1.fetchall()
            s = sum(r[1] for r in first if r) + sum(r[1] for r in rest)
            c.commit()
            t2.close()
            rep.exact.append("w%d r%d second_tra %s s=%s n=%d" % (w, rnd, iso, s, len(rest) + 25))
            rep.count("client_cases")
        except Exception as exc:         # noqa: BLE001
            rep.violation("case error second_tra", exc)
            safe_rollback(c)
        # 7: a named client cursor and WHERE CURRENT OF
        try:
            k1 = c.cursor()
            k1.execute("select id, v from t where id between ? and ? and mod(id, 8) = ? for update", (a, b, w))
            k1.set_cursor_name("C%d" % w)
            ksum.execute(Q_SUM, (a, b, w))
            before = tuple(ksum.fetchone())
            changed = 0
            for row in iter(k1.fetchone, None):
                if row[0] % 3 == 0:
                    kupd.execute("update t set v = v + 3 where current of C%d" % w)
                    changed += 1
            ksum.execute(Q_SUM, (a, b, w))
            after = tuple(ksum.fetchone())
            kref.execute(SUM_REF, (a, b, w))
            ref = tuple(kref.fetchone())
            c.commit()
            if after != ref or after[1] != before[1] + 3 * changed:
                rep.violation("client current of", (w, rnd, iso, before, after, ref, changed))
            rep.exact.append("w%d r%d client_current_of %s %s %s" % (w, rnd, iso, after, changed))
            rep.count("client_cases")
        except Exception as exc:         # noqa: BLE001
            rep.violation("case error client_current_of", exc)
            safe_rollback(c)
        # 8: a prepared query keeps its copy, own UPDATE, the same query again; a window of 16 ids is on one
        # page most of the time, and a copy is used again only when the next execution starts on its page
        try:
            for lo in range(a, b - 15, 16):
                ksum.execute(Q_SUM, (lo, lo + 15, w))
                before = tuple(ksum.fetchone())
                ksum.execute(Q_SUM, (lo, lo + 15, w))
                kupd.execute("update t set v = v + 5 where id between ? and ? and mod(id, 16) = ?", (lo, lo + 15, w))
                changed = kupd.affected_rows
                ksum.execute(Q_SUM, (lo, lo + 15, w))
                after = tuple(ksum.fetchone())
                if after != (before[0], before[1] + 5 * changed):
                    rep.violation("prepared + own DML", (w, rnd, iso, lo, before, after, changed))
                rep.exact.append("w%d r%d prepared_own_dml %d %s %s" % (w, rnd, lo, iso, after))
            c.commit()
            rep.count("client_cases")
        except Exception as exc:         # noqa: BLE001
            rep.violation("case error prepared_own_dml", exc)
            safe_rollback(c)
        rep.count("rounds")
    c.close()


def writer(seed):
    rnd = random.Random(seed)
    c = mt.connect(db)
    c.main_transaction.default_tpb = mt.tpb("RCC")
    k = c.cursor()
    while not workers_done.is_set():
        try:
            for _ in range(5):
                i = rnd.randrange(ROWS // 8) * 8 + 4 + rnd.randrange(4)
                k.execute("update t set v = v + 1 where id = ?", (i,))
            c.commit()
            rep.count("writer_commit")
        except Exception as exc:         # noqa: BLE001
            if not mt.is_expected_error(exc):
                rep.violation("writer error", exc)
            safe_rollback(c)
    c.close()


def workers_then_stop():
    threads = [threading.Thread(target=mt.guarded(rep, "worker")(worker), args=(w,)) for w in range(opt["workers"])]
    for t in threads:
        t.start()
    for t in threads:
        t.join()
    workers_done.set()


targets = [(workers_then_stop, ())]
targets += [(mt.guarded(rep, "writer")(writer), (opt["seed"] * 1000 + i,)) for i in range(opt["writers"])]
mt.run_threads(targets)
rep.exact.sort()
delta = mt.stats_delta(mt.page_copy_stats(cur), stats0)
con.commit()
con.close()
rep.info["stats"] = delta
extra_ok = True
if mt.page_copy_on() and delta is not None and (delta["copies"] == 0 or delta["taken"] == 0):
    rep.info["no_copies"] = True
    extra_ok = False
rep.finish(require={"rounds": opt["rounds"] * opt["workers"], "writer_commit": 1}, extra_ok=extra_ok)
