"""pagecopy_mt_13_recursive.py <root> <db file> [key=value ...] - MT-13 of PAGE-COPY-MT-TEST-PLAN-2026-12-20.md:
recursive CTE and self joins.

NODE(id, parent_id, amount): a binary tree (parent = (id - 1) / 2), depth about 15 for 20 000 nodes, index on
PARENT_ID. Writers move amounts between two random nodes: the total and the count never change.
Readers (SNAPSHOT, READ COMMITTED READ CONSISTENCY):
  cte        recursive CTE from the root: count, sum, hash of (id, amount)
  cte_join   recursive CTE that joins NODE again on each level
  self_join  NODE n1 JOIN NODE n2 ON n2.parent_id = n1.id, plus the root in a subquery of the same statement
  corr       a correlated subquery on NODE in the select list (count of children)
Oracle O1: count and total of every query. O2 (SNAPSHOT): the hash of the CTE equals an explicit cursor over
NODE (rows only: the tree and the sums are made by the PSQL loop). A sentinel finds stale copies.
Options: seconds, rows, writers, readers, iso, page_size, seed, create."""
import random
import sys
import time

import pagecopy_mt_common as mt

root, db, opt = mt.parse_args(sys.argv, {"seconds": 60.0, "rows": 20000, "writers": 4, "readers": 8,
                                         "iso": ["SN", "RCC"], "page_size": 8192, "seed": 1, "create": 1})
mt.init(root)
rep = mt.Report("MT-13", opt)
N = opt["rows"]
if opt["create"]:
    mt.create_db(db, opt["page_size"])
con = mt.connect(db)
cur = con.cursor()
if opt["create"]:
    cur.execute("create table node (id integer not null, parent_id integer, amount bigint, pad varchar(100), "
                "constraint node_pk primary key (id))")
    cur.execute("create index node_parent on node (parent_id)")
    con.commit()
    cur.execute("""execute block as declare i integer = 0;
    begin
      while (i < %d) do
      begin
        insert into node values (:i, iif(:i = 0, null, (:i - 1) / 2), 100, lpad('', 60, uuid_to_char(gen_uuid())));
        i = i + 1;
      end
    end""" % N)
    con.commit()
sent = mt.Sentinel(con, rep, db, create=bool(opt["create"]))
TOTAL = 100 * N
stats0 = mt.page_copy_stats(cur)
con.commit()
STOP = mt.stop_time(opt["seconds"])
HASH = "sum(mod(hash(id || ':' || amount), 1000000007))"
Q = {
    "cte": """with recursive r as (
        select id, amount from node where id = 0
        union all
        select n.id, n.amount from node n join r on n.parent_id = r.id)
      select count(*), sum(amount), %s from r""" % HASH,
    "cte_join": """with recursive r as (
        select id, amount from node where id = 0
        union all
        select n.id, n.amount from r join node p on p.id = r.id join node n on n.parent_id = p.id)
      select count(*), sum(amount) from r""",
    "self_join": """select count(*), sum(n2.amount) + (select amount from node where id = 0)
      from node n1 join node n2 on n2.parent_id = n1.id""",
    "corr": "select count(*), sum((select count(*) from node c where c.parent_id = n1.id)) from node n1",
}
EXPECT = {"cte": (N, TOTAL), "cte_join": (N, TOTAL), "self_join": (N - 1, TOTAL), "corr": (N, N - 1)}
REF = """execute block returns (c bigint, s bigint, h bigint) as
  declare i integer; declare a bigint;
  declare cr cursor for (select id, amount from node);
begin c = 0; s = 0; h = 0; open cr;
  while (1 = 1) do
  begin fetch cr into :i, :a; if (row_count = 0) then leave;
    c = c + 1; s = s + a; h = h + mod(hash(i || ':' || a), 1000000007); end
  close cr; suspend; end"""


def writer(seed):
    rnd = random.Random(seed)
    c = mt.connect(db)
    c.main_transaction.default_tpb = mt.tpb("RCC")
    k = c.cursor()
    while time.time() < STOP:
        try:
            a = rnd.randrange(N)
            b = min(N - 1, max(0, a + rnd.randint(-40, 40)))
            d = rnd.randint(1, 20)
            k.execute("update node set amount = amount - ? where id = ?", (d, a))
            k.execute("update node set amount = amount + ? where id = ?", (d, b))
            c.commit()
            rep.count("writer_commit")
        except Exception as exc:     # noqa: BLE001
            if not mt.is_expected_error(exc):
                rep.violation("writer error", exc)
            if c.main_transaction.is_active():
                c.rollback()
    c.close()


def reader(seed, iso):
    rnd = random.Random(seed)
    c = mt.connect(db)
    c.main_transaction.default_tpb = mt.tpb(iso)
    ks = {name: c.cursor() for name in Q}
    kref = c.cursor()
    while time.time() < STOP:
        try:
            for name in rnd.sample(list(Q), len(Q)):
                sent.check(c, iso)
                ks[name].execute(Q[name])
                row = tuple(ks[name].fetchone())
                if row[:2] != EXPECT[name]:
                    rep.violation("O1 " + name, (iso, row))
                if name == "cte" and iso == "SN":
                    kref.execute(REF)
                    ref = tuple(kref.fetchone())
                    if ref != row:
                        rep.violation("O2 cte", (row, ref))
                    rep.count("o2_checks")
                rep.count("q_" + name)
            rep.count("reads_" + iso)
            c.commit()
        except Exception as exc:     # noqa: BLE001
            rep.violation("reader error", exc)
            if c.main_transaction.is_active():
                c.rollback()
    c.close()


targets = [(mt.guarded(rep, "writer")(writer), (opt["seed"] * 1000 + i,)) for i in range(opt["writers"])]
targets.append((mt.guarded(rep, "sentinel")(sent.toucher), ()))
targets += [(mt.guarded(rep, "reader")(reader), (opt["seed"] * 1000 + 100 + i, opt["iso"][i % len(opt["iso"])]))
            for i in range(opt["readers"])]
mt.run_threads(targets)
delta = mt.stats_delta(mt.page_copy_stats(cur), stats0)
con.commit()
con.close()
rep.info["stats"] = delta
need = {"writer_commit": 1, "sentinel_touches": 2}
for iso in opt["iso"]:
    need["reads_" + iso] = 1
rep.finish(require=need)
