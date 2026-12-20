"""pagecopy_mt_14_gtt.py <root> <db file> [key=value ...] - MT-14 of PAGE-COPY-MT-TEST-PLAN-2026-12-20.md:
GTT and precommitted transactions (READ ONLY READ COMMITTED transactions, which can write only to GTT).

Each connection fills its GTT_P (ON COMMIT PRESERVE ROWS) and works on it alone; every step has one right
result, so each connection checks itself (O1) and writes "exact" lines (O5: equal with the copy off and on).
One round, on a window of 16 ids (one page or two):
  1 reader transaction R (SNAPSHOT, READ COMMITTED READ CONSISTENCY or RECORD VERSION): prepared SUM of the
    window, twice (copy made)
  2 writer transaction W of the same connection: READ ONLY READ COMMITTED (precommitted) in half of the
    connections, READ WRITE READ COMMITTED in the other half; it adds 1 to every record of the window
  3 R again, twice (the copy now holds the records of W): W is not committed, R must not see its change
    (for R the record of a precommitted W is "active", see check_precommitted)
  4 W commits; R again: READ COMMITTED sees +16, SNAPSHOT does not
  5 a sentinel (table SENT_X, see the common module) shows stale copies of a normal table
  6 GTT_D (ON COMMIT DELETE ROWS): insert 16 records, read them twice (copy made), commit: the next
    transaction must see no record of GTT_D
Options: seconds, connections, rows (per connection), page_size, create."""
import sys
import time

import pagecopy_mt_common as mt

root, db, opt = mt.parse_args(sys.argv, {"seconds": 60.0, "connections": 8, "rows": 20000, "page_size": 8192,
                                         "create": 1})
mt.init(root)
rep = mt.Report("MT-14", opt)
ROWS = opt["rows"]
if opt["create"]:
    mt.create_db(db, opt["page_size"])
    con = mt.connect(db)
    cur = con.cursor()
    cur.execute("create global temporary table gtt_p (id integer not null primary key, v bigint, pad varchar(200)) "
                "on commit preserve rows")
    cur.execute("create global temporary table gtt_d (id integer not null primary key, v bigint, pad varchar(200)) "
                "on commit delete rows")
    con.commit()
    con.close()
c0 = mt.connect(db)
sent = mt.Sentinel(c0, rep, db, create=bool(opt["create"]))
c0.close()
STOP = mt.stop_time(opt["seconds"])
Q_SUM = "select count(*), sum(v) from gtt_p where id between ? and ? plan (gtt_p index (rdb$primary1))"
Q_D = "select count(*), sum(v) from gtt_d where id between ? and ?"
READ_ONLY_RC = mt.DRV.TPB(isolation=mt.DRV.Isolation.READ_COMMITTED_READ_CONSISTENCY,
                          access_mode=mt.DRV.TraAccessMode.READ).get_buffer()


def fix_plan_name(c):
    k = c.cursor()
    k.execute("select trim(rdb$index_name) from rdb$indices where rdb$relation_name = 'GTT_P'")
    name = k.fetchone()[0]
    c.commit()
    return Q_SUM.replace("rdb$primary1", name)


def conn(n):
    iso = ("SN", "RCC", "RCV")[n % 3]
    precommitted = n % 2 == 0
    c = mt.connect(db)
    q_sum = fix_plan_name(c)
    k = c.cursor()
    k.execute("""execute block as declare i integer = 0;
    begin
      while (i < %d) do begin insert into gtt_p values (:i, :i, lpad('', 150, uuid_to_char(gen_uuid()))); i = i + 1; end
    end""" % ROWS)
    c.commit()
    model = {}                       # window -> sum of V committed in GTT_P
    tr = c.transaction_manager(mt.tpb(iso))
    tw = c.transaction_manager(READ_ONLY_RC if precommitted else mt.tpb("RCC"))
    kr, kr2, kd = tr.cursor(), tr.cursor(), tr.cursor()
    kw = tw.cursor()
    rnd = 0
    try:
        while time.time() < STOP:
            lo = (rnd * 16 * 7) % (ROWS - 16)
            hi = lo + 15
            base = model.get(lo, sum(range(lo, hi + 1)))
            tr.begin()
            kr.execute(q_sum, (lo, hi))
            r1 = tuple(kr.fetchone())
            kr.execute(q_sum, (lo, hi))
            r1b = tuple(kr.fetchone())
            tw.begin()
            kw.execute("update gtt_p set v = v + 1 where id between ? and ?", (lo, hi))
            if kw.affected_rows != 16:
                rep.violation("W affected rows", (n, kw.affected_rows))
            kr.execute(q_sum, (lo, hi))
            r2 = tuple(kr.fetchone())
            kr.execute(q_sum, (lo, hi))
            r2b = tuple(kr.fetchone())
            if r2b != r2:
                rep.violation("O1 window repeat", (n, iso, precommitted, lo, r2, r2b))
            tw.commit()
            kr.execute(q_sum, (lo, hi))
            r3 = tuple(kr.fetchone())
            sent.check(tr, iso)
            tr.commit()
            model[lo] = base + 16
            want3 = base if iso == "SN" else base + 16
            if (r1, r1b, r2) != ((16, base),) * 3 or r3 != (16, want3):
                rep.violation("O1 window", (n, iso, precommitted, lo, base, r1, r1b, r2, r3))
            # GTT_D: the rows end with the transaction
            tr.begin()
            kd.execute("""execute block (a integer = ?) as declare i integer = 0;
                begin while (i < 16) do begin insert into gtt_d values (:a + :i, :i, 'x'); i = i + 1; end end""",
                       (lo,))
            kr2.execute(Q_D, (lo, hi))
            d1 = tuple(kr2.fetchone())
            kr2.execute(Q_D, (lo, hi))
            d2 = tuple(kr2.fetchone())
            tr.commit()
            tr.begin()
            kr2.execute(Q_D, (lo, hi))
            d3 = tuple(kr2.fetchone())
            tr.commit()
            if d1 != (16, 120) or d2 != (16, 120) or d3[0] != 0:
                rep.violation("O1 gtt_d", (n, lo, d1, d2, d3))
            rep.exact.append("c%d r%d %s %s %s %s" % (n, rnd, r1, r2, r3, d3))
            rep.count("rounds")
            rnd += 1
    except Exception as exc:         # noqa: BLE001
        rep.violation("connection error", (n, iso, precommitted, str(exc)[:300]))
    for t in (tr, tw):
        try:
            if t.is_active():
                t.rollback()
            t.close()
        except Exception:            # noqa: BLE001
            pass
    c.close()
    rep.info.setdefault("rounds", {})[n] = rnd


mt.run_threads([(mt.guarded(rep, "conn")(conn), (n,)) for n in range(opt["connections"])] +
               [(mt.guarded(rep, "sentinel")(sent.toucher), ())])
# the number of rounds differs between runs: compare the same first rounds of every connection
first = min(rep.info.get("rounds", {0: 0}).values())
rep.exact = sorted(x for x in rep.exact if int(x.split()[1][1:]) < min(first, 50))
rep.finish(require={"rounds": opt["connections"], "sentinel_touches": 2})
