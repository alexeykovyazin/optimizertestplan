"""gen103.py <out file> - writes the test 103 (EXISTS / NOT EXISTS with an equality and other conditions of the
outer tables becomes a semi-join / an anti-join). The same body runs on two databases: 'tstsqc'
(SubQueryConversion = true, the queries Jnn) and 'tst2def' (the default settings, the queries Snn)."""
import io
import sys

HEAD = """-- Test 103: EXISTS, IN and NOT EXISTS with an equality and other conditions of the outer tables.
-- The optimizer note 4.84. With SubQueryConversion = true such a sub-query becomes a semi-join or an anti-join:
-- the equality is the key of the join, the other conditions ("<>", "<", BETWEEN, OR, IS NULL) are checked for
-- every pair of rows with equal keys. Before, only the equalities were taken out of the sub-query, and a
-- sub-query with any other reference to the outer tables stayed a sub-query.
-- The aliases: "tstsqc" (SubQueryConversion = true) and "tst2def" (the default settings: the sub-queries
-- stay sub-queries). Every alias gets a database of its own with the same data.
-- P has 500 rows, C and D have 800 rows each (D has no index by K, C has an index by K),
-- E is empty. K, J have NULLs.
-- Every query Jnn must return the same values as the query Snn.
-- Expected plans of Jnn (one PLAN line means a join, two or more mean a sub-query):
--   01-06, 08-10, 13, 17, 21, 22, 24, 26-30: a hash join with D (HASH (..., D NATURAL)), no sub-query;
--   07: a hash join, the condition of the outer table filters P; 23: a hash join with the empty E;
--   14, 15, 16, 31: nested loops through the primary key of C;
--   11 (IN: the inequality is inside the derived table of IN), 12 (NOT IN with nullable keys and a
--   correlation), 18 (no equality), 19 (a nested sub-query in the condition), 20 (RAND in the condition):
--   stay sub-queries.
-- 25: DELETE by the EXISTS of 01, then the count of the rows left.
set bail off;
set names utf8;
"""

SETUP = """create database '%(db)s' user SYSDBA default character set utf8;
create table p (id int not null primary key, k int, j int, x int);
create table c (id int not null primary key, k int, j int, x int);
create table d (id int not null primary key, k int, j int, x int);
create table e (id int not null primary key, k int, x int);
commit;
set term ^;
execute block as
  declare i int = 1;
  declare h int;
begin
  while (i <= 500) do
  begin
    h = mod(i * 7919 + 13, 100003);
    insert into p (id, k, j, x) values (:i,
      iif(mod(:i, 10) = 0, null, mod(:h, 60)),
      iif(mod(:i, 7) = 0, null, mod(:h, 5)),
      mod(:i, 4));
    i = i + 1;
  end
  i = 1;
  while (i <= 800) do
  begin
    h = mod(i * 104729 + 7, 100019);
    insert into c (id, k, j, x) values (:i,
      iif(mod(:i, 9) = 0, null, mod(:h, 40) * 2),
      iif(mod(:i, 5) = 0, null, mod(:h, 5)),
      mod(:h, 3));
    i = i + 1;
  end
end^
set term ;^
commit;
insert into d select * from c;
commit;
create index c_k on c (k);
commit;
select rdb$config_value from rdb$config where rdb$config_name = 'SubQueryConversion';
set list on;
set plan on;
"""

QUERIES = [
    ("the form of DSB 094: an equality and an inequality",
     "select '%(q)s' q, count(*) c, sum(p.id) s from p where exists (select 1 from d where d.k = p.k and d.x <> p.x);"),
    ("NOT EXISTS with the same conditions",
     "select '%(q)s' q, count(*) c, sum(p.id) s from p where not exists (select 1 from d where d.k = p.k and d.x <> p.x);"),
    ("a comparison of columns with NULLs",
     "select '%(q)s' q, count(*) c, sum(p.id) s from p where exists (select 1 from d where d.k = p.k and d.j < p.j);"),
    ("NOT EXISTS, a comparison of columns with NULLs",
     "select '%(q)s' q, count(*) c, sum(p.id) s from p where not exists (select 1 from d where d.k = p.k and d.j < p.j);"),
    ("OR with IS NULL of the inner column",
     "select '%(q)s' q, count(*) c, sum(p.id) s from p where exists (select 1 from d where d.k = p.k and (d.j <> p.j or d.j is null));"),
    ("NOT EXISTS, OR with IS NULL of the outer column",
     "select '%(q)s' q, count(*) c, sum(p.id) s from p where not exists (select 1 from d where d.k = p.k and (d.j <> p.j or p.j is null));"),
    ("EXISTS, an inequality over the outer table only (it filters the outer table)",
     "select '%(q)s' q, count(*) c, sum(p.id) s from p where exists (select 1 from d where d.k = p.k and p.x > 1);"),
    ("NOT EXISTS, an inequality over the outer table only (a part of the match)",
     "select '%(q)s' q, count(*) c, sum(p.id) s from p where not exists (select 1 from d where d.k = p.k and p.x > 1);"),
    ("BETWEEN with the outer values",
     "select '%(q)s' q, count(*) c, sum(p.id) s from p where exists (select 1 from d where d.k = p.k and d.x between p.x and p.x + 1);"),
    ("NOT EXISTS, an expression of both tables",
     "select '%(q)s' q, count(*) c, sum(p.id) s from p where not exists (select 1 from d where d.k = p.k and d.id + p.id > 700);"),
    ("IN with a correlated inequality",
     "select '%(q)s' q, count(*) c, sum(p.id) s from p where p.k in (select d.k from d where d.x <> p.x);"),
    ("NOT IN with a correlated inequality (stays a sub-query: the keys are nullable)",
     "select '%(q)s' q, count(*) c, sum(p.id) s from p where p.k not in (select d.k from d where d.x <> p.x);"),
    ("EXISTS and NOT EXISTS together (DSB 094)",
     "select '%(q)s' q, count(*) c, sum(p.id) s from p where exists (select 1 from d where d.k = p.k and d.x <> p.x)\n"
     "  and not exists (select 1 from c where c.k = p.k and c.j = 2 and c.x <> p.x);"),
    ("nested loops through the primary key of the inner table",
     "select '%(q)s' q, count(*) c, sum(p.id) s from p where p.id between 71 and 99\n"
     "  and exists (select 1 from c where c.id = p.k and c.x <> p.x);"),
    ("NOT EXISTS, nested loops",
     "select '%(q)s' q, count(*) c, sum(p.id) s from p where p.id between 71 and 99\n"
     "  and not exists (select 1 from c where c.id = p.k and c.x <> p.x);"),
    ("NOT EXISTS, nested loops, an inequality over the outer table only",
     "select '%(q)s' q, count(*) c, sum(p.id) s from p where p.id between 71 and 99\n"
     "  and not exists (select 1 from c where c.id = p.k and p.x > 1);"),
    ("the key is IS NOT DISTINCT FROM (the NULL keys match)",
     "select '%(q)s' q, count(*) c, sum(p.id) s from p where exists (select 1 from d where d.k is not distinct from p.k and d.x <> p.x);"),
    ("no equality (stays a sub-query)",
     "select '%(q)s' q, count(*) c, sum(p.id) s from p where exists (select 1 from d where d.x < p.x - 2);"),
    ("a nested sub-query in the condition (stays a sub-query)",
     "select '%(q)s' q, count(*) c, sum(p.id) s from p where exists (select 1 from d where d.k = p.k\n"
     "  and d.x <> (select min(c.x) from c where c.k = p.j * 2));"),
    ("RAND in the condition (stays a sub-query)",
     "select '%(q)s' q, count(*) c, sum(p.id) s from p where exists (select 1 from d where d.k = p.k\n"
     "  and d.x <> p.x + cast(rand() * 0 as int));"),
    ("the outer part is a join, the inequality compares the inner table with its second table",
     "select '%(q)s' q, count(*) c, sum(p.id) s from p join c on c.id = p.id\n"
     "  where exists (select 1 from d where d.k = p.k and d.j <> c.j);"),
    ("GROUP BY above the semi-join (four rows)",
     "select '%(q)s' q, p.x, count(*) c from p where exists (select 1 from d where d.k = p.k and d.x <> p.x)\n"
     "  group by p.x order by p.x;"),
    ("NOT EXISTS, the inner table is empty",
     "select '%(q)s' q, count(*) c, sum(p.id) s from p where not exists (select 1 from e where e.k = p.k and e.x <> p.x);"),
    ("the table joined to itself (DSB 094)",
     "select '%(q)s' q, count(*) c, sum(d1.id) s from d d1 where exists (select 1 from d d2 where d1.k = d2.k and d1.x <> d2.x);"),
    None,   # 25: DELETE, see below
    ("two keys and an inequality",
     "select '%(q)s' q, count(*) c, sum(p.id) s from p where exists (select 1 from d where d.k = p.k and d.j = p.j and d.x <> p.x);"),
    ("the inner side is a derived table with GROUP BY",
     "select '%(q)s' q, count(*) c, sum(p.id) s from p where exists (select 1 from (select k, max(x) mx from d group by k) g\n"
     "  where g.k = p.k and g.mx <> p.x);"),
    ("the search for duplicates: the table joined to itself, a comparison of RDB$DB_KEY",
     "select '%(q)s' q, count(*) c, sum(d1.id) s from d d1 where exists (select 1 from d d2 where d2.k = d1.k\n"
     "  and d2.rdb$db_key < d1.rdb$db_key);"),
    ("EXISTS, OR of two ANDs over both tables (the optimizer derives P.X IN (1, 3) from it)",
     "select '%(q)s' q, count(*) c, sum(p.id) s from p where exists (select 1 from d where d.k = p.k\n"
     "  and ((p.x = 1 and d.x = 2) or (p.x = 3 and d.x = 0)));"),
    ("NOT EXISTS, the same OR (the derived condition must not filter the outer table)",
     "select '%(q)s' q, count(*) c, sum(p.id) s from p where not exists (select 1 from d where d.k = p.k\n"
     "  and ((p.x = 1 and d.x = 2) or (p.x = 3 and d.x = 0)));"),
    ("NOT EXISTS, the same OR, nested loops",
     "select '%(q)s' q, count(*) c, sum(p.id) s from p where p.id between 71 and 99\n"
     "  and not exists (select 1 from c where c.id = p.k and ((p.x = 1 and c.x = 2) or (p.x = 3 and c.x = 0)));"),
]

DELETE = """set plan off;
-- %(q)s: DELETE by the EXISTS of 01
delete from p where exists (select 1 from d where d.k = p.k and d.x <> p.x);
select '%(q)s' q, count(*) c, sum(p.id) s from p;
rollback;
set plan on;
"""


def body(prefix, db):
    out = [SETUP % {'db': db}]
    for n, item in enumerate(QUERIES, 1):
        q = '%s%02d' % (prefix, n)
        if item is None:
            out.append(DELETE % {'q': q})
            continue
        note, sql = item
        out.append('-- %s: %s\n%s\n' % (q, note, sql % {'q': q}))
    out.append('set plan off;\nrollback;\ndrop database;\n')
    return ''.join(out)


def main():
    text = HEAD + body('J', 'tstsqc') + body('S', 'tst2def')
    io.open(sys.argv[1], 'w', encoding='utf-8', newline='\n').write(text)


if __name__ == '__main__':
    main()
