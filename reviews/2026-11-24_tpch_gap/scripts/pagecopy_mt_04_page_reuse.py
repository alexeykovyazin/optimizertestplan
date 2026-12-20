"""pagecopy_mt_04_page_reuse.py <root> <db file> [key=value ...] - MT-04 of PAGE-COPY-MT-TEST-PLAN-2026-12-20.md:
freed data pages and record numbers used again while readers keep page copies between the openings of a stream.

Table SLOT: about 25 records on a data page of 8 KB. A cleaner works on a region of records: it deletes all of
them, waits until the garbage is collected (the data pages become empty and are freed), then inserts the same
keys again with a new generation number. The new records take the freed pages and record numbers.
Every record of the region always has the same generation in one committed state: a reader must see the region
complete with one generation, or empty. Readers (SNAPSHOT and READ COMMITTED READ CONSISTENCY) use prepared
statements again and again: index range of the region, join of a small key table with the region (inner
stream), walk by RDB$DB_KEY; in SNAPSHOT the result must be the same in the whole transaction and equal to an
explicit PSQL cursor (oracle O2). Rows outside the region never change: their count and sum are checked too.
Options: seconds, rows, region, readers, iso, page_size, seed, create."""
import random
import sys
import time

import pagecopy_mt_common as mt

root, db, opt = mt.parse_args(sys.argv, {"seconds": 60.0, "rows": 30000, "region": 600, "readers": 8,
                                         "iso": ["SN", "RCC"], "page_size": 8192, "seed": 1, "create": 1})
mt.init(root)
rep = mt.Report("MT-04", opt)
ROWS, REG = opt["rows"], opt["region"]
R0 = ROWS // 2                       # region = keys R0 .. R0 + REG - 1
if opt["create"]:
    mt.create_db(db, opt["page_size"])
con = mt.connect(db)
cur = con.cursor()
if opt["create"]:
    cur.execute("create table slot (id bigint not null, k integer not null, gen integer, v bigint, "
                "pad varchar(1000), constraint slot_pk primary key (id))")
    cur.execute("create index slot_k on slot (k)")
    cur.execute("create table probe (k integer not null, constraint probe_pk primary key (k))")
    con.commit()
    cur.execute("""execute block as declare i integer = 0;
    begin
      while (i < %d) do
      begin
        insert into slot values (:i, :i, 0, :i, lpad('', 250 + mod(:i, 60), uuid_to_char(gen_uuid())));
        i = i + 1;
      end
    end""" % ROWS)
    for k in range(R0 + 100, R0 + 112):      # 12 neighbouring keys: one data page, the inner stream copies it
        cur.execute("insert into probe values (?)", (k,))
    con.commit()
cur.execute("select count(*) from probe")
NPROBE = cur.fetchone()[0]


def one_page_keys(c, lo, hi, n):
    """n neighbouring keys whose records are on one data page (record numbers without a gap)."""
    k = c.cursor()
    k.execute("select k, rdb$db_key from slot where k between ? and ? order by k", (lo, hi))
    run = []
    for key, dbk in k.fetchall():
        recno = int.from_bytes(dbk[4:8], "little")
        if run and (key != run[-1][0] + 1 or recno != run[-1][1] + 1):
            run = []
        run.append((key, recno))
        if len(run) == n + 2:            # not the first and the last record of the page
            return run[1][0], run[n][0]
    raise RuntimeError("no %d keys on one page" % n)


# 12 neighbouring keys outside the region on one page (the copy is made only when a stream reads several
# records of one page in a row): only the toucher changes them
SMALL = one_page_keys(con, R0 - 300, R0 - 1, 12)
cur.execute("select count(*), sum(v) from slot where (k < ? or k >= ?) and k not between ? and ?",
            (R0, R0 + REG) + SMALL)
OUTSIDE = tuple(cur.fetchone())
con.commit()
stats0 = mt.page_copy_stats(cur)
con.commit()
STOP = mt.stop_time(opt["seconds"])
SUM_V = sum(range(R0, R0 + REG))

Q_REGION = ("select count(*), min(gen), max(gen), sum(v), sum(mod(hash(id || ':' || gen || ':' || pad), 1000000007)) "
            "from slot where k between ? and ? plan (slot index (slot_k))")
Q_REGION_REF = """execute block (a integer = ?, b integer = ?)
  returns (c bigint, g1 integer, g2 integer, s bigint, h bigint) as
  declare i bigint; declare g integer; declare vv bigint; declare p varchar(1000);
  declare cr cursor for (select id, gen, v, pad from slot where k between :a and :b plan (slot index (slot_k)));
begin
  c = 0; s = 0; h = 0;
  open cr;
  while (1 = 1) do
  begin
    fetch cr into :i, :g, :vv, :p;
    if (row_count = 0) then leave;
    c = c + 1; s = s + vv; h = h + mod(hash(i || ':' || g || ':' || p), 1000000007);
    if (g1 is null or g < g1) then g1 = g;
    if (g2 is null or g > g2) then g2 = g;
  end
  close cr;
  suspend;
end"""
Q_PROBE = ("select count(*), min(s.gen), max(s.gen) from probe p join slot s on s.k = p.k "
           "plan join (p natural, s index (slot_k))")
Q_DBKEY = """execute block (a integer = ?, b integer = ?) returns (c bigint, s bigint) as
  declare kk char(8) character set octets; declare vv bigint;
begin c = 0; s = 0;
  for select rdb$db_key from slot where k between :a and :b into :kk do
  begin select v from slot where rdb$db_key = :kk into :vv; c = c + 1; s = s + vv; end
  suspend; end"""
Q_OUTSIDE = "select count(*), sum(v) from slot where (k < ? or k >= ?) and k not between ? and ?"
# 12 neighbouring keys (one data page): the next execution starts on the page that the copy holds
Q_SMALL = "select count(*), min(gen), max(gen), sum(v) from slot where k between ? and ? plan (slot index (slot_k))"
SMALL_SUM = sum(range(SMALL[0], SMALL[1] + 1))


def data_pages(c):
    """Data page sequence numbers of the region records (record number / records per page)."""
    k = c.cursor()
    k.execute("select rdb$record_version, rdb$db_key from slot where k between ? and ?", (R0, R0 + REG - 1))
    pages = set()
    for _, key in k.fetchall():
        recno = int.from_bytes(key[4:8], "little") | (int.from_bytes(key[2:4], "little") << 32 if False else 0)
        pages.add(recno // 64)       # records per page is not known here: a coarse group is enough
    return pages


def cleaner():
    c = mt.connect(db)
    c.main_transaction.default_tpb = mt.tpb("RCC")
    k = c.cursor()
    gen = 0
    while time.time() < STOP - 2:
        before = data_pages(c)
        c.commit()
        k.execute("delete from slot where k between ? and ?", (R0, R0 + REG - 1))
        c.commit()
        # cooperative or combined garbage collection: read the region in new transactions until it is clean
        t_end = time.time() + 10
        while time.time() < t_end:
            k.execute("select count(*) from slot where k between ? and ?", (R0, R0 + REG - 1))
            k.fetchone()
            c.commit()
            if not mt.record_versions(db, ["SLOT"]).get("SLOT"):
                break
            time.sleep(0.2)
        gen += 1
        k.execute("""execute block (g integer = ?, a integer = ?, n integer = ?) as declare i integer = 0;
            begin
              while (i < n) do
              begin
                insert into slot values (:a + :i, :a + :i, :g, :a + :i,
                  lpad('', 250 + mod(:a + :i, 60), uuid_to_char(gen_uuid())));
                i = i + 1;
              end
            end""", (gen, R0, REG))
        c.commit()
        after = data_pages(c)
        c.commit()
        rep.count("generations")
        if before & after:
            rep.count("page_groups_reused", len(before & after))
    c.close()


def toucher():
    c = mt.connect(db)
    c.main_transaction.default_tpb = mt.tpb("RCC")
    k = c.cursor()
    while time.time() < STOP:
        try:
            k.execute("update slot set v = v + 1000 where k between ? and ?", SMALL)
            c.commit()
            rep.count("touches")
        except Exception as exc:     # noqa: BLE001
            if not mt.is_expected_error(exc):
                rep.violation("toucher error", exc)
            rep.error("toucher", exc)
            c.rollback()
        time.sleep(3)       # a page with back versions is not copied: after GC the readers copy it again
    c.close()


def check_region(iso, row, where):
    c, g1, g2, s = row[0], row[1], row[2], row[3]
    if c == 0:
        rep.count("region_empty")
        return
    if c != REG or g1 != g2 or s % 1000 != SUM_V % 1000:
        rep.violation("O1 region " + where, (iso, row[:4]))


def reader(seed, iso):
    rnd = random.Random(seed)
    c = mt.connect(db)
    c.main_transaction.default_tpb = mt.tpb(iso)
    kr, kref, kp, kd, ko, ks = (c.cursor() for _ in range(6))
    while time.time() < STOP:
        try:
            t_end = time.time() + rnd.uniform(0.3, 2)
            first = None
            while time.time() < min(t_end, STOP):
                kr.execute(Q_REGION, (R0, R0 + REG - 1))
                row = tuple(kr.fetchone())
                check_region(iso, row, "range")
                if iso == "SN":
                    if first is None:
                        first = row
                    elif row != first:
                        rep.violation("SN repeat region", (first[:4], row[:4]))
                    kref.execute(Q_REGION_REF, (R0, R0 + REG - 1))
                    ref = tuple(kref.fetchone())
                    if (ref[0] or 0) != row[0] or (row[0] and ref != row):
                        rep.violation("O2 region", (row, ref))
                    rep.count("o2_checks")
                for _ in range(3):
                    # explicit cursor first (no copy), then the statement with the copy: in SNAPSHOT both are
                    # equal, in READ COMMITTED the later read can not show fewer touches than the earlier one
                    kref.execute(Q_REGION_REF, SMALL)
                    ref = tuple(kref.fetchone())
                    ks.execute(Q_SMALL, SMALL)
                    sm = tuple(ks.fetchone())
                    n_copy, rest = divmod(sm[3] - SMALL_SUM, 12000)
                    n_ref = (ref[3] - SMALL_SUM) // 12000
                    if sm[0] != 12 or sm[1] != sm[2] or rest:
                        rep.violation("O1 small range", (iso, sm))
                    elif (iso == "SN" and n_copy != n_ref) or n_copy < n_ref:
                        rep.violation("O2 small range", (iso, n_ref, n_copy))
                    rep.count("small_checks")
                kp.execute(Q_PROBE)
                p = tuple(kp.fetchone())
                if p[0] not in (0, NPROBE) or p[1] != p[2]:
                    rep.violation("O1 probe join", (iso, p))
                if iso == "SN" and ((p[0] != 0) != (row[0] != 0) or (p[0] and p[1] != row[1])):
                    rep.violation("SN probe join vs region", (p, row[:4]))
                kd.execute(Q_DBKEY, (R0, R0 + REG - 1))
                d = tuple(kd.fetchone())
                if d[0] not in (0, REG) or (d[0] and d[1] % 1000 != SUM_V % 1000):
                    rep.violation("O1 dbkey walk", (iso, d))
                if rnd.random() < 0.1:
                    ko.execute(Q_OUTSIDE, (R0, R0 + REG) + SMALL)
                    o = tuple(ko.fetchone())
                    if o != OUTSIDE:
                        rep.violation("O1 outside", (iso, o, OUTSIDE))
                rep.count("reads_" + iso)
                if iso != "SN" and rnd.random() < 0.3:
                    c.commit()
            if c.main_transaction.is_active():
                c.commit()
        except Exception as exc:     # noqa: BLE001
            rep.violation("reader error", exc)
            try:
                c.rollback()
            except Exception:        # noqa: BLE001
                pass
    c.close()


targets = [(mt.guarded(rep, "cleaner")(cleaner), ()), (mt.guarded(rep, "toucher")(toucher), ())]
for i in range(opt["readers"]):
    targets.append((mt.guarded(rep, "reader")(reader), (opt["seed"] * 1000 + i, opt["iso"][i % len(opt["iso"])])))
mt.run_threads(targets)
delta = mt.stats_delta(mt.page_copy_stats(cur), stats0)
con.commit()
con.close()
rep.info["stats"] = delta
extra_ok = True
if mt.page_copy_on() and delta is not None and (delta["copies"] == 0 or delta["taken"] == 0):
    rep.info["no_copies"] = True
    extra_ok = False
need = {"generations": 2}
for iso in opt["iso"]:
    need["reads_" + iso] = 1
rep.finish(require=need, extra_ok=extra_ok)
