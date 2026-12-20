"""pagecopy_mt_01_transfer.py <root> <db file> [key=value ...] - MT-01 of PAGE-COPY-MT-TEST-PLAN-2026-12-20.md.

Table ACC: blocks of 16 records (blk = id / 16, about 2 blocks on a data page of 8 KB).
Writers move amounts between two records of one block and move records to another data page (delete and
insert with the same id in one transaction); half of the work goes to 32 "hot" blocks.
Readers (oracle O1): the count and the sum of a block and of the whole table do not change.
  - hot block query (index bitmap), the same prepared statement again and again: in one transaction, in new
    statements and in new transactions. This is where a stale copy is used: the copy of the previous run is
    kept when the stream asks the same page again. A stale page together with a moved record on a fresh page
    gives 15 or 17 records in the block.
  - join of the small table HOT (pairs of neighbouring blocks) with ACC by blk: the inner stream is opened for
    every outer record and keeps its copy.
  - whole table: full scan, full index range, index order, join with a small table, walk by RDB$DB_KEY.
In SNAPSHOT the hash of the block rows read with the copy is compared with an explicit PSQL cursor
(no copy) in the same transaction (oracle O2).
Options: seconds, rows, writers, readers, iso (SN,RCC), page_size, seed, create (1 = new database)."""
import random
import sys
import time

import pagecopy_mt_common as mt

root, db, opt = mt.parse_args(sys.argv, {"seconds": 60.0, "rows": 200000, "writers": 4, "readers": 8,
                                         "iso": ["SN", "RCC"], "page_size": 8192, "seed": 1, "create": 1})
mt.init(root)
rep = mt.Report("MT-01", opt)

BLK = 16
HOT = list(range(100, 132))         # 16 pairs of neighbouring blocks
if opt["create"]:
    mt.create_db(db, opt["page_size"])
con = mt.connect(db)
cur = con.cursor()
if opt["create"]:
    cur.execute("create table acc (id bigint not null, blk integer not null, grp integer, amount bigint, "
                "ver integer, pad varchar(200), constraint acc_pk primary key (id))")
    cur.execute("create index acc_blk on acc (blk)")
    cur.execute("create table grp (grp integer not null, name varchar(20), constraint grp_pk primary key (grp))")
    cur.execute("create table hot (blk integer not null, constraint hot_pk primary key (blk))")
    con.commit()
    cur.execute("""execute block as
    declare i integer = 0;
    begin
      while (i < 1000) do begin insert into grp values (:i, 'g' || :i); i = i + 1; end
      i = 0;
      while (i < %d) do
      begin
        insert into acc (id, blk, grp, amount, ver, pad)
          values (:i, :i / %d, mod(:i, 1000), 1000, 0, lpad('', 150 + mod(:i, 40), uuid_to_char(gen_uuid())));
        i = i + 1;
      end
    end""" % (opt["rows"], BLK))
    for b in HOT:
        cur.execute("insert into hot values (?)", (b,))
    con.commit()
cur.execute("select count(*), sum(amount) from acc")
COUNT0, SUM0 = cur.fetchone()
con.commit()
stats0 = mt.page_copy_stats(cur)
con.commit()

ROWS = opt["rows"]
NBLK = ROWS // BLK
STOP = mt.stop_time(opt["seconds"])
HOT_EXPECT = (BLK * len(HOT), BLK * 1000 * len(HOT))

FULL = {
    "full": "select count(*), sum(amount) from acc",
    "bitmap": "select count(*), sum(amount) from acc where id >= 0 plan (acc index (acc_pk))",
    "order": """execute block returns (c bigint, s bigint) as declare a bigint;
      begin c = 0; s = 0;
        for select amount from acc plan (acc order acc_pk) order by id into :a do begin c = c + 1; s = s + a; end
        suspend; end""",
    "join_small": "select count(*), sum(a.amount) from acc a join grp g on g.grp = a.grp "
                  "plan join (a natural, g index (grp_pk))",
    "dbkey": """execute block returns (c bigint, s bigint) as declare k char(8) character set octets; declare a bigint;
      begin c = 0; s = 0;
        for select rdb$db_key from acc into :k do
        begin select amount from acc where rdb$db_key = :k into :a; c = c + 1; s = s + a; end
        suspend; end""",
}
Q_BLK = ("select count(*), sum(amount), sum(mod(hash(id || ':' || amount || ':' || ver), 1000000007)) "
         "from acc where blk = ? plan (acc index (acc_blk))")
Q_BLK_REF = """execute block (b integer = ?) returns (c bigint, s bigint, h bigint) as
  declare i bigint; declare a bigint; declare v integer;
  declare cr cursor for (select id, amount, ver from acc where blk = :b plan (acc index (acc_blk)));
begin
  c = 0; s = 0; h = 0;
  open cr;
  while (1 = 1) do
  begin
    fetch cr into :i, :a, :v;
    if (row_count = 0) then leave;
    c = c + 1; s = s + a; h = h + mod(hash(i || ':' || a || ':' || v), 1000000007);
  end
  close cr;
  suspend;
end"""
Q_HOTJOIN = ("select count(*), sum(a.amount) from hot h join acc a on a.blk = h.blk "
             "plan join (h natural, a index (acc_blk))")


def writer(seed):
    rnd = random.Random(seed)
    c = mt.connect(db)
    c.main_transaction.default_tpb = mt.tpb("RCC")
    k = c.cursor()
    while time.time() < STOP:
        try:
            blk = rnd.choice(HOT) if rnd.random() < 0.5 else rnd.randrange(NBLK)
            a = blk * BLK + rnd.randrange(BLK)
            if rnd.random() < 0.7:
                b = blk * BLK + rnd.randrange(BLK)
                d = rnd.randint(1, 50)
                k.execute("update acc set amount = amount - ?, ver = ver + 1 where id = ?", (d, a))
                n1 = k.affected_rows
                k.execute("update acc set amount = amount + ?, ver = ver + 1 where id = ?", (d, b))
                if n1 != 1 or k.affected_rows != 1:
                    rep.violation("writer update count", (a, b, n1, k.affected_rows))
                    c.rollback()
                    continue
            else:
                # move the record to another data page: delete and insert with the same id
                # WITH LOCK: no other transaction may change the record between this read and the delete
                k.execute("select blk, grp, amount, ver, pad from acc where id = ? with lock", (a,))
                row = k.fetchone()
                if row is None:
                    rep.violation("writer move: record not found", a)
                    c.rollback()
                    continue
                k.execute("delete from acc where id = ?", (a,))
                k.execute("insert into acc (id, blk, grp, amount, ver, pad) values (?, ?, ?, ?, ?, ?)",
                          (a, row[0], row[1], row[2], row[3] + 1, row[4]))
                rep.count("writer_move")
            if rnd.random() < 0.1:
                c.rollback()
                rep.count("writer_rollback")
            else:
                c.commit()
                rep.count("writer_commit")
        except Exception as exc:     # noqa: BLE001
            if not mt.is_expected_error(exc):
                rep.violation("writer error", exc)
            rep.error("writer", exc)
            try:
                c.rollback()
            except Exception:        # noqa: BLE001
                pass
    c.close()


def reader(seed, iso):
    rnd = random.Random(seed)
    c = mt.connect(db)
    c.main_transaction.default_tpb = mt.tpb(iso)
    kb = c.cursor()         # the hot block query keeps its prepared statement (and the stream copy)
    kr = c.cursor()
    kj = c.cursor()
    kf = c.cursor()
    names = list(FULL)
    blk = rnd.choice(HOT)
    n = 0
    while time.time() < STOP:
        try:
            if rnd.random() < 0.3:
                blk = rnd.choice(HOT)
            for _ in range(3):
                kb.execute(Q_BLK, (blk,))
                row = tuple(kb.fetchone())
                if row[:2] != (BLK, BLK * 1000):
                    rep.violation("O1 hot block", (iso, blk, row))
                rep.count("reads_block_" + iso)
                if iso == "SN":
                    kr.execute(Q_BLK_REF, (blk,))
                    ref = tuple(kr.fetchone())
                    if ref != row:
                        rep.violation("O2 hot block", (iso, blk, row, ref))
                    rep.count("o2_checks")
            if n % 4 == 0:
                kj.execute(Q_HOTJOIN)
                row = tuple(kj.fetchone())
                if row != HOT_EXPECT:
                    rep.violation("O1 hot join", (iso, row, HOT_EXPECT))
                rep.count("reads_join_" + iso)
            if n % 25 == 0:
                name = names[(n // 25) % len(names)]
                kf.execute(FULL[name])
                row = tuple(kf.fetchone())
                if row != (COUNT0, SUM0):
                    rep.violation("O1 " + name, (iso, row, (COUNT0, SUM0)))
                rep.count("reads_full_" + iso)
            if rnd.random() < 0.5:
                c.commit()
            n += 1
        except Exception as exc:     # noqa: BLE001
            rep.violation("reader error", exc)
            try:
                c.rollback()
            except Exception:        # noqa: BLE001
                pass
    if c.main_transaction.is_active():
        c.commit()
    c.close()


targets = [(mt.guarded(rep, "writer")(writer), (opt["seed"] * 1000 + i + 1,)) for i in range(opt["writers"])]
for i in range(opt["readers"]):
    targets.append((mt.guarded(rep, "reader")(reader), (opt["seed"] * 1000 + 100 + i,
                                                         opt["iso"][i % len(opt["iso"])])))
mt.run_threads(targets)

cur.execute("select count(*), sum(amount) from acc")
final = tuple(cur.fetchone())
if final != (COUNT0, SUM0):
    rep.violation("final state", final)
con.commit()
delta = mt.stats_delta(mt.page_copy_stats(cur), stats0)
con.commit()
con.close()
rep.info["stats"] = delta
need = {"writer_commit": 1, "writer_move": 1}
for iso in opt["iso"]:
    need["reads_block_" + iso] = 1
    need["reads_full_" + iso] = 1
if "SN" in opt["iso"]:
    need["o2_checks"] = 1
extra_ok = True
if mt.page_copy_on() and delta is not None and (delta["copies"] == 0 or delta["taken"] == 0):
    rep.info["no_copies"] = True     # the test did not exercise the copy
    extra_ok = False
rep.finish(require=need, extra_ok=extra_ok)
