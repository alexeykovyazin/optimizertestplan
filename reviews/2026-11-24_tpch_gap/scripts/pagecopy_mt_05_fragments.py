"""pagecopy_mt_05_fragments.py <root> <db file> [key=value ...] - MT-05 of PAGE-COPY-MT-TEST-PLAN-2026-12-20.md:
records that become fragmented (longer than a data page) and short again, BLOBs, a table that grows and
shrinks while readers scan it.

Table FRAG: PAYLOAD up to 12 000 bytes (a fragmented record on a page of 8 KB), H = SHA-256 of PAYLOAD,
LEN = its length, B = a BLOB of 10 bytes .. 200 KB, BH = HASH(B). Writers change the length of PAYLOAD and the
BLOB in one statement; a writer inserts and deletes batches of 2 000 records with ids >= 1 000 000.
Readers: every row must have H = SHA-256(PAYLOAD), LEN = length, BH = HASH(B) (a record read half old and half
new would break this). SNAPSHOT: the count is the same at the start and the end of the transaction, and the
hash of all rows read with the copy equals an explicit PSQL cursor (oracle O2).
Options: seconds, rows, writers, readers, iso (SN,RCC,RCV), page_size, seed, create."""
import random
import sys
import time

import pagecopy_mt_common as mt

root, db, opt = mt.parse_args(sys.argv, {"seconds": 60.0, "rows": 4000, "writers": 4, "readers": 8,
                                         "iso": ["SN", "RCC"], "page_size": 8192, "seed": 1, "create": 1})
mt.init(root)
rep = mt.Report("MT-05", opt)
ROWS = opt["rows"]
SET_ROW = """execute block (i integer = ?, n integer = ?, bn integer = ?) as
  declare p varchar(12000) character set none; declare b blob sub_type binary;
begin
  p = lpad(cast('' as varchar(1) character set none), n, cast(uuid_to_char(gen_uuid()) as varchar(36) character set none));
  b = lpad(cast('' as varchar(1) character set octets), bn, cast(uuid_to_char(gen_uuid()) as varchar(36) character set octets));
  b = b || b || b || b;
  update frag set payload = :p, len = char_length(:p), h = crypt_hash(:p using sha256), b = :b, bh = hash(:b),
    ver = ver + 1 where id = :i;
end"""
if opt["create"]:
    mt.create_db(db, opt["page_size"])
con = mt.connect(db)
cur = con.cursor()
if opt["create"]:
    cur.execute("create table frag (id integer not null, len integer, payload varchar(12000) character set none, "
                "h varbinary(32), b blob sub_type binary, bh bigint, ver integer, "
                "constraint frag_pk primary key (id))")
    con.commit()
    cur.execute("""execute block as declare i integer = 0; declare p varchar(12000) character set none;
    begin
      while (i < %d) do
      begin
        p = lpad('', 20 + mod(:i * 37, 12000 - 20), uuid_to_char(gen_uuid()));
        insert into frag values (:i, char_length(:p), :p, crypt_hash(:p using sha256), :p, hash(cast(:p as blob)), 0);
        i = i + 1;
      end
    end""" % ROWS)
    con.commit()
    cur.execute("update frag set bh = hash(b)")
    con.commit()
sent = mt.Sentinel(con, rep, db, create=bool(opt["create"]))
stats0 = mt.page_copy_stats(cur)
con.commit()
STOP = mt.stop_time(opt["seconds"])

BAD_ROWS = ("select count(*) from frag where h is distinct from crypt_hash(payload using sha256) "
            "or len is distinct from char_length(payload) or bh is distinct from hash(b)")
COUNT_ALL = "select count(*) from frag"
# a short index range: the primary records of fragmented rows come from the copy, their fragments not
BAD_RANGE = ("select count(*), sum(case when h is distinct from crypt_hash(payload using sha256) "
             "or len is distinct from char_length(payload) or bh is distinct from hash(b) then 1 else 0 end), "
             "sum(mod(hash(id || ':' || ver || ':' || len), 1000000007)) "
             "from frag where id between ? and ? plan (frag index (frag_pk))")
RANGE_REF = """execute block (a integer = ?, b integer = ?) returns (c bigint, s bigint) as
  declare i integer; declare v integer; declare l integer;
  declare cr cursor for (select id, ver, len from frag where id between :a and :b plan (frag index (frag_pk)));
begin c = 0; s = 0; open cr;
  while (1 = 1) do
  begin fetch cr into :i, :v, :l; if (row_count = 0) then leave;
    c = c + 1; s = s + mod(hash(i || ':' || v || ':' || l), 1000000007); end
  close cr; suspend; end"""
HASH_COPY = "select count(*), sum(mod(hash(id || ':' || ver || ':' || len), 1000000007)), sum(mod(bh, 1000003)) from frag"
HASH_REF = """execute block returns (c bigint, s bigint, t bigint) as
  declare i integer; declare v integer; declare l integer; declare x bigint;
  declare cr cursor for (select id, ver, len, bh from frag);
begin c = 0; s = 0; t = 0;
  open cr;
  while (1 = 1) do
  begin
    fetch cr into :i, :v, :l, :x;
    if (row_count = 0) then leave;
    c = c + 1; s = s + mod(hash(i || ':' || v || ':' || l), 1000000007); t = t + mod(coalesce(x, 0), 1000003);
  end
  close cr; suspend;
end"""


def writer(seed):
    rnd = random.Random(seed)
    c = mt.connect(db)
    c.main_transaction.default_tpb = mt.tpb("RCC")
    k = c.cursor()
    while time.time() < STOP:
        try:
            i = rnd.randrange(ROWS)
            n = rnd.choice([10, 100, 3000, 9000, 12000])
            bn = rnd.choice([3, 300, 30000])     # the BLOB is 4 times longer: up to 120 KB
            k.execute(SET_ROW, (i, n, bn))
            if rnd.random() < 0.1:
                c.rollback()
            else:
                c.commit()
                rep.count("writer_commit")
        except Exception as exc:     # noqa: BLE001
            if not mt.is_expected_error(exc):
                rep.violation("writer error", exc)
            rep.error("writer", exc)
            c.rollback()
    c.close()


def grower():
    c = mt.connect(db)
    c.main_transaction.default_tpb = mt.tpb("RCC")
    k = c.cursor()
    base = 1_000_000
    while time.time() < STOP:
        k.execute("""execute block (a integer = ?) as declare i integer = 0; declare p varchar(12000) character set none;
          begin
            while (i < 2000) do
            begin
              p = lpad('', 50 + mod(:i * 13, 400), uuid_to_char(gen_uuid()));
              insert into frag values (:a + :i, char_length(:p), :p, crypt_hash(:p using sha256), null, null, 0);
              i = i + 1;
            end
          end""", (base,))
        c.commit()
        time.sleep(0.5)
        k.execute("delete from frag where id >= ?", (base,))
        c.commit()
        base += 10_000
        rep.count("grow_cycles")
    c.close()


def reader(seed, iso):
    rnd = random.Random(seed)
    c = mt.connect(db)
    c.main_transaction.default_tpb = mt.tpb(iso)
    kb, kc, kh, kr, kg, kgr = (c.cursor() for _ in range(6))
    while time.time() < STOP:
        try:
            if iso == "SN":
                kc.execute(COUNT_ALL)
                n0 = kc.fetchone()[0]
            for _ in range(20):
                lo = rnd.randrange(ROWS - 30)
                for _ in range(3):
                    if iso == "SN":
                        kgr.execute(RANGE_REF, (lo, lo + 24))
                        ref = tuple(kgr.fetchone())
                    kg.execute(BAD_RANGE, (lo, lo + 24))
                    g = tuple(kg.fetchone())
                    if g[1]:
                        rep.violation("range row check", (iso, lo, g))
                    if iso == "SN" and (g[0], g[2]) != ref:
                        rep.violation("O2 range", (lo, g, ref))
                sent.check(c, iso)
                rep.count("range_reads")
            kb.execute(BAD_ROWS)
            bad = kb.fetchone()[0]
            if bad:
                rep.violation("row check", (iso, bad))
            rep.count("reads_" + iso)
            if iso == "SN":
                if rnd.random() < 0.3:
                    kh.execute(HASH_COPY)
                    h1 = tuple(kh.fetchone())
                    kr.execute(HASH_REF)
                    h2 = tuple(kr.fetchone())
                    if h1 != h2:
                        rep.violation("O2 hash", (h1, h2))
                    rep.count("o2_checks")
                kc.execute(COUNT_ALL)
                n1 = kc.fetchone()[0]
                if n0 != n1:
                    rep.violation("SN count changed", (n0, n1))
            c.commit()
        except Exception as exc:     # noqa: BLE001
            rep.violation("reader error", exc)
            c.rollback()
    c.close()


targets = [(mt.guarded(rep, "writer")(writer), (opt["seed"] * 1000 + i,)) for i in range(opt["writers"])]
targets.append((mt.guarded(rep, "grower")(grower), ()))
targets.append((mt.guarded(rep, "sentinel")(sent.toucher), ()))
for i in range(opt["readers"]):
    targets.append((mt.guarded(rep, "reader")(reader), (opt["seed"] * 1000 + 100 + i,
                                                         opt["iso"][i % len(opt["iso"])])))
mt.run_threads(targets)
kf = con.cursor()
kf.execute(BAD_ROWS)
if kf.fetchone()[0]:
    rep.violation("final row check", "bad rows")
con.commit()
delta = mt.stats_delta(mt.page_copy_stats(cur), stats0)
con.commit()
con.close()
rep.info["stats"] = delta
extra_ok = True
if mt.page_copy_on() and delta is not None and (delta["copies"] == 0 or delta["taken"] == 0):
    rep.info["no_copies"] = True
    extra_ok = False
need = {"writer_commit": 1, "grow_cycles": 1, "sentinel_touches": 2}
for iso in opt["iso"]:
    need["reads_" + iso] = 1
rep.finish(require=need, extra_ok=extra_ok)
