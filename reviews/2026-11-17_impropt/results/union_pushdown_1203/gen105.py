"""gen105.py <out file> - writes the test 105 (a union joined by an equality to a table that gives few rows is read
through the indices of its branches). The same body runs on two databases: 'tstujp' (the default settings, the
queries Pnn) and 'tstujpoff' (UnionJoinPushdown = false, the queries Nnn)."""
import io
import sys

HEAD = """-- Test 105: a union joined by an equality to a table that gives few rows. The optimizer note 4.86, the setting
-- UnionJoinPushdown (true by default).
-- "(SELECT ... FROM A UNION ALL SELECT ... FROM B) U JOIN T ON U.K = T.ID WHERE <few rows of T>": by default
-- the union is read whole and T is looked up for every row of it. With the setting the optimizer reads T first
-- and looks the union up through the indices of its branches (A_K, B_K) for every row of T.
-- The aliases: "tstujp" (the default settings) and "tstujpoff" (UnionJoinPushdown = false). Every alias gets a
-- database of its own with the same data.
-- A has 20 000 rows, B has 10 000 rows (indices by K), T has 500 rows (5 rows with GRP = 7), D has 100 rows,
-- C has 1000 rows, X has 300 rows and no index by K.
-- Every query Pnn must return the same values as the query Nnn.
-- The line READS after a query: the records of A and B the attachment has read since the previous READS line,
-- by a full scan (ASEQ, BSEQ) and by an index (AIDX, BIDX).
-- Expected plans of Pnn: T (or the tables joined before the union) first, then U A INDEX (A_K), U B INDEX (B_K):
--   01, 02, 06, 07, 12, 13, 14, 15, 16 (a view), 18: the union is read through the indices, ASEQ = BSEQ = 0
--   (30 000 records by full scans in Nnn, 298 records through the indices in Pnn for 01);
--   03 (T gives all its rows), 04 (a branch has no index for the key), 05 (a table is joined to the union without
--   an index), 08 (UNION without ALL), 11 (the key of a branch is an expression), 17 (two unions): the union is
--   read whole, the plan is the same as in Nnn;
--   10 (a left join) and 19 (T.ID BETWEEN goes to the branches as U.K BETWEEN): the union is read through the
--   indices in both databases, the plan is the same as in Nnn.
set bail off;
set names utf8;
"""

SETUP = """create database '%(db)s' user SYSDBA default character set utf8;
create table a (k int, d int, c int, v int);
create table b (k int, d int, c int, v int);
create table x (k int, d int, c int, v int);
create table t (id int not null primary key, grp int, name varchar(20));
create table d (id int not null primary key, x int);
create table c (id int not null primary key, x int);
create table rd (tag varchar(10), n bigint);
commit;
set term ^;
execute block as
  declare i int = 1;
begin
  while (i <= 20000) do
  begin
    insert into a values (iif(mod(:i, 211) = 0, null, mod(:i * 7, 500) + 1), mod(:i, 100) + 1, mod(:i * 3, 1000) + 1, mod(:i, 50));
    i = i + 1;
  end
  i = 1;
  while (i <= 10000) do
  begin
    insert into b values (iif(mod(:i, 97) = 0, null, mod(:i * 11, 500) + 1), mod(:i, 100) + 1, mod(:i * 7, 1000) + 1, mod(:i, 40));
    i = i + 1;
  end
  i = 1;
  while (i <= 300) do
  begin
    insert into x values (mod(:i, 500) + 1, mod(:i, 100) + 1, mod(:i, 1000) + 1, mod(:i, 30));
    i = i + 1;
  end
  i = 1;
  while (i <= 500) do
  begin
    insert into t values (:i, mod(:i, 100), 'T' || :i);
    i = i + 1;
  end
  i = 1;
  while (i <= 100) do
  begin
    insert into d values (:i, mod(:i, 5));
    i = i + 1;
  end
  i = 1;
  while (i <= 1000) do
  begin
    insert into c values (:i, mod(:i, 9));
    i = i + 1;
  end
end^
-- the records of A and B the attachment has read since the previous call: by a full scan and by an index
create procedure reads (tag varchar(10)) returns (q varchar(10), aseq bigint, aidx bigint, bseq bigint, bidx bigint) as
  declare cur bigint;
  declare prev bigint;
  declare step int = 1;
begin
  q = tag;
  while (step <= 4) do
  begin
    cur = null;
    prev = null;
    select iif(:step in (1, 3), r.mon$record_seq_reads, r.mon$record_idx_reads)
      from mon$attachments a
      join mon$table_stats ts on ts.mon$stat_id = a.mon$stat_id and ts.mon$stat_group = 1
      join mon$record_stats r on r.mon$stat_id = ts.mon$record_stat_id and r.mon$stat_group = ts.mon$stat_group
      where a.mon$attachment_id = current_connection and ts.mon$table_name = iif(:step <= 2, 'A', 'B')
      into :cur;
    cur = coalesce(cur, 0);
    select n from rd where tag = 'S' || :step into :prev;
    delete from rd where tag = 'S' || :step;
    insert into rd values ('S' || :step, :cur);
    if (step = 1) then aseq = cur - coalesce(prev, 0);
    if (step = 2) then aidx = cur - coalesce(prev, 0);
    if (step = 3) then bseq = cur - coalesce(prev, 0);
    if (step = 4) then bidx = cur - coalesce(prev, 0);
    step = step + 1;
  end
  suspend;
end^
set term ;^
commit;
create index a_k on a (k);
create index b_k on b (k);
create view vu (k, d, c, v) as select k, d, c, v from a union all select k, d, c, v from b;
commit;
select rdb$config_value from rdb$config where rdb$config_name = 'UnionJoinPushdown';
set list on;
select q from reads('%(p)sR00');
commit;
"""

U = "(select k, d, c, v from a union all select k, d, c, v from b) u"

QUERIES = [
    ("the union and a table that gives 5 rows",
     "select '%(q)s' q, count(*) c, sum(u.v) s from " + U + " join t on t.id = u.k where t.grp = 7;"),
    ("the same and two tables joined to the union by their primary keys",
     "select '%(q)s' q, count(*) c, sum(u.v + d.x + c.x) s from " + U + "\n"
     "  join t on t.id = u.k join d on d.id = u.d join c on c.id = u.c where t.grp = 7 and d.x < 4;"),
    ("the table gives all its rows: the union is read whole",
     "select '%(q)s' q, count(*) c, sum(u.v) s from " + U + " join t on t.id = u.k;"),
    ("a branch has no index for the key: the union is read whole",
     "select '%(q)s' q, count(*) c, sum(u.v) s from (select k, d, c, v from a union all select k, d, c, v from x) u\n"
     "  join t on t.id = u.k where t.grp = 7;"),
    ("a table is joined to the union without an index: the union is read whole",
     "select '%(q)s' q, count(*) c, sum(u.v + x.v) s from " + U + "\n"
     "  join t on t.id = u.k join x on x.d = u.d where t.grp = 7 and x.v = 1;"),
    ("the branches have WHERE clauses and expressions",
     "select '%(q)s' q, count(*) c, sum(u.v) s from (select k, d, c, v * 2 as v from a where v > 10\n"
     "  union all select k, d, c, v + 1 from b where d < 50) u join t on t.id = u.k where t.grp = 7;"),
    ("three branches",
     "select '%(q)s' q, count(*) c, sum(u.v) s from (select k, v from a union all select k, v from b\n"
     "  union all select k, v from a where v = 3) u join t on t.id = u.k where t.grp = 7;"),
    ("UNION without ALL (a derived table with DISTINCT)",
     "select '%(q)s' q, count(*) c, sum(u.v) s from (select k, d, c, v from a union select k, d, c, v from b) u\n"
     "  join t on t.id = u.k where t.grp = 7;"),
    None,   # 09: reserved
    ("a left join of the table to the union",
     "select '%(q)s' q, count(*) c, sum(u.v) s from t left join " + U + " on u.k = t.id where t.grp = 7;"),
    ("the key of a branch is an expression",
     "select '%(q)s' q, count(*) c, sum(u.v) s from (select k + 0 as k, v from a union all select k, v from b) u\n"
     "  join t on t.id = u.k where t.grp = 7;"),
    ("the rows of the union with a NULL key do not match",
     "select '%(q)s' q, count(*) c, count(u.k) s from " + U + " join t on t.id = u.k where t.grp in (7, 8);"),
    ("GROUP BY above the join (two rows)",
     "select '%(q)s' q, t.grp x, count(*) c, sum(u.v) s from " + U + " join t on t.id = u.k\n"
     "  where t.grp in (7, 8) group by t.grp order by t.grp;"),
    ("the form of DSB 054: DISTINCT, three tables, a condition of a column of the union",
     "select '%(q)s' q, count(*) c, sum(id) s from (select distinct c.id, c.x from " + U + ", t, d, c\n"
     "  where u.k = t.id and u.d = d.id and u.c = c.id and t.grp = 7 and d.x < 4 and u.v between 5 and 35);"),
    "BLOCK",  # 15
    ("a view with UNION ALL",
     "select '%(q)s' q, count(*) c, sum(u.v) s from vu u join t on t.id = u.k where t.grp = 7;"),
    ("two unions in one join",
     "select '%(q)s' q, count(*) c, sum(u.v + w.v) s from " + U + "\n"
     "  join (select k, v from x union all select k, v from x where v = 1) w on w.k = u.k\n"
     "  join t on t.id = u.k where t.grp = 7;"),
    ("ORDER BY the key of the table (the first 3 rows)",
     "select first 3 '%(q)s' q, t.id x, u.v c, u.d s from " + U + " join t on t.id = u.k\n"
     "  where t.grp = 7 order by t.id, u.v, u.d;"),
    ("the table is read through its primary key",
     "select '%(q)s' q, count(*) c, sum(u.v) s from " + U + " join t on t.id = u.k where t.id between 10 and 12;"),
]

BLOCK = """-- %(q)s: the same join in PSQL, the condition of the table uses a variable
set term ^;
execute block returns (q varchar(10), c int, s bigint) as
  declare g int = 7;
begin
  q = '%(q)s';
  select count(*), sum(u.v) from (select k, d, c, v from a union all select k, d, c, v from b) u
    join t on t.id = u.k where t.grp = :g into :c, :s;
  suspend;
end^
set term ;^
"""


def body(prefix, db):
    out = [SETUP % {'db': db, 'p': prefix}]
    for n, item in enumerate(QUERIES, 1):
        q = '%s%02d' % (prefix, n)
        if item is None:
            continue
        out.append('set plan on;\n')
        if item == 'BLOCK':
            out.append(BLOCK % {'q': q})
        else:
            note, sql = item
            out.append('-- %s: %s\n%s\n' % (q, note, sql % {'q': q}))
        out.append("set plan off;\nselect * from reads('%sR%s');\ncommit;\n" % (prefix, q[1:]))
    out.append('drop database;\n')
    return ''.join(out)


def main():
    text = HEAD + body('P', 'tstujp') + body('N', 'tstujpoff')
    io.open(sys.argv[1], 'w', encoding='utf-8', newline='\n').write(text)


if __name__ == '__main__':
    main()
