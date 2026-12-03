-- Test 105: a union joined by an equality to a table that gives few rows. The optimizer note 4.86, the setting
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
create database 'tstujp' user SYSDBA default character set utf8;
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
select q from reads('PR00');
commit;
set plan on;
-- P01: the union and a table that gives 5 rows
select 'P01' q, count(*) c, sum(u.v) s from (select k, d, c, v from a union all select k, d, c, v from b) u join t on t.id = u.k where t.grp = 7;
set plan off;
select * from reads('PR01');
commit;
set plan on;
-- P02: the same and two tables joined to the union by their primary keys
select 'P02' q, count(*) c, sum(u.v + d.x + c.x) s from (select k, d, c, v from a union all select k, d, c, v from b) u
  join t on t.id = u.k join d on d.id = u.d join c on c.id = u.c where t.grp = 7 and d.x < 4;
set plan off;
select * from reads('PR02');
commit;
set plan on;
-- P03: the table gives all its rows: the union is read whole
select 'P03' q, count(*) c, sum(u.v) s from (select k, d, c, v from a union all select k, d, c, v from b) u join t on t.id = u.k;
set plan off;
select * from reads('PR03');
commit;
set plan on;
-- P04: a branch has no index for the key: the union is read whole
select 'P04' q, count(*) c, sum(u.v) s from (select k, d, c, v from a union all select k, d, c, v from x) u
  join t on t.id = u.k where t.grp = 7;
set plan off;
select * from reads('PR04');
commit;
set plan on;
-- P05: a table is joined to the union without an index: the union is read whole
select 'P05' q, count(*) c, sum(u.v + x.v) s from (select k, d, c, v from a union all select k, d, c, v from b) u
  join t on t.id = u.k join x on x.d = u.d where t.grp = 7 and x.v = 1;
set plan off;
select * from reads('PR05');
commit;
set plan on;
-- P06: the branches have WHERE clauses and expressions
select 'P06' q, count(*) c, sum(u.v) s from (select k, d, c, v * 2 as v from a where v > 10
  union all select k, d, c, v + 1 from b where d < 50) u join t on t.id = u.k where t.grp = 7;
set plan off;
select * from reads('PR06');
commit;
set plan on;
-- P07: three branches
select 'P07' q, count(*) c, sum(u.v) s from (select k, v from a union all select k, v from b
  union all select k, v from a where v = 3) u join t on t.id = u.k where t.grp = 7;
set plan off;
select * from reads('PR07');
commit;
set plan on;
-- P08: UNION without ALL (a derived table with DISTINCT)
select 'P08' q, count(*) c, sum(u.v) s from (select k, d, c, v from a union select k, d, c, v from b) u
  join t on t.id = u.k where t.grp = 7;
set plan off;
select * from reads('PR08');
commit;
set plan on;
-- P10: a left join of the table to the union
select 'P10' q, count(*) c, sum(u.v) s from t left join (select k, d, c, v from a union all select k, d, c, v from b) u on u.k = t.id where t.grp = 7;
set plan off;
select * from reads('PR10');
commit;
set plan on;
-- P11: the key of a branch is an expression
select 'P11' q, count(*) c, sum(u.v) s from (select k + 0 as k, v from a union all select k, v from b) u
  join t on t.id = u.k where t.grp = 7;
set plan off;
select * from reads('PR11');
commit;
set plan on;
-- P12: the rows of the union with a NULL key do not match
select 'P12' q, count(*) c, count(u.k) s from (select k, d, c, v from a union all select k, d, c, v from b) u join t on t.id = u.k where t.grp in (7, 8);
set plan off;
select * from reads('PR12');
commit;
set plan on;
-- P13: GROUP BY above the join (two rows)
select 'P13' q, t.grp x, count(*) c, sum(u.v) s from (select k, d, c, v from a union all select k, d, c, v from b) u join t on t.id = u.k
  where t.grp in (7, 8) group by t.grp order by t.grp;
set plan off;
select * from reads('PR13');
commit;
set plan on;
-- P14: the form of DSB 054: DISTINCT, three tables, a condition of a column of the union
select 'P14' q, count(*) c, sum(id) s from (select distinct c.id, c.x from (select k, d, c, v from a union all select k, d, c, v from b) u, t, d, c
  where u.k = t.id and u.d = d.id and u.c = c.id and t.grp = 7 and d.x < 4 and u.v between 5 and 35);
set plan off;
select * from reads('PR14');
commit;
set plan on;
-- P15: the same join in PSQL, the condition of the table uses a variable
set term ^;
execute block returns (q varchar(10), c int, s bigint) as
  declare g int = 7;
begin
  q = 'P15';
  select count(*), sum(u.v) from (select k, d, c, v from a union all select k, d, c, v from b) u
    join t on t.id = u.k where t.grp = :g into :c, :s;
  suspend;
end^
set term ;^
set plan off;
select * from reads('PR15');
commit;
set plan on;
-- P16: a view with UNION ALL
select 'P16' q, count(*) c, sum(u.v) s from vu u join t on t.id = u.k where t.grp = 7;
set plan off;
select * from reads('PR16');
commit;
set plan on;
-- P17: two unions in one join
select 'P17' q, count(*) c, sum(u.v + w.v) s from (select k, d, c, v from a union all select k, d, c, v from b) u
  join (select k, v from x union all select k, v from x where v = 1) w on w.k = u.k
  join t on t.id = u.k where t.grp = 7;
set plan off;
select * from reads('PR17');
commit;
set plan on;
-- P18: ORDER BY the key of the table (the first 3 rows)
select first 3 'P18' q, t.id x, u.v c, u.d s from (select k, d, c, v from a union all select k, d, c, v from b) u join t on t.id = u.k
  where t.grp = 7 order by t.id, u.v, u.d;
set plan off;
select * from reads('PR18');
commit;
set plan on;
-- P19: the table is read through its primary key
select 'P19' q, count(*) c, sum(u.v) s from (select k, d, c, v from a union all select k, d, c, v from b) u join t on t.id = u.k where t.id between 10 and 12;
set plan off;
select * from reads('PR19');
commit;
drop database;
create database 'tstujpoff' user SYSDBA default character set utf8;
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
select q from reads('NR00');
commit;
set plan on;
-- N01: the union and a table that gives 5 rows
select 'N01' q, count(*) c, sum(u.v) s from (select k, d, c, v from a union all select k, d, c, v from b) u join t on t.id = u.k where t.grp = 7;
set plan off;
select * from reads('NR01');
commit;
set plan on;
-- N02: the same and two tables joined to the union by their primary keys
select 'N02' q, count(*) c, sum(u.v + d.x + c.x) s from (select k, d, c, v from a union all select k, d, c, v from b) u
  join t on t.id = u.k join d on d.id = u.d join c on c.id = u.c where t.grp = 7 and d.x < 4;
set plan off;
select * from reads('NR02');
commit;
set plan on;
-- N03: the table gives all its rows: the union is read whole
select 'N03' q, count(*) c, sum(u.v) s from (select k, d, c, v from a union all select k, d, c, v from b) u join t on t.id = u.k;
set plan off;
select * from reads('NR03');
commit;
set plan on;
-- N04: a branch has no index for the key: the union is read whole
select 'N04' q, count(*) c, sum(u.v) s from (select k, d, c, v from a union all select k, d, c, v from x) u
  join t on t.id = u.k where t.grp = 7;
set plan off;
select * from reads('NR04');
commit;
set plan on;
-- N05: a table is joined to the union without an index: the union is read whole
select 'N05' q, count(*) c, sum(u.v + x.v) s from (select k, d, c, v from a union all select k, d, c, v from b) u
  join t on t.id = u.k join x on x.d = u.d where t.grp = 7 and x.v = 1;
set plan off;
select * from reads('NR05');
commit;
set plan on;
-- N06: the branches have WHERE clauses and expressions
select 'N06' q, count(*) c, sum(u.v) s from (select k, d, c, v * 2 as v from a where v > 10
  union all select k, d, c, v + 1 from b where d < 50) u join t on t.id = u.k where t.grp = 7;
set plan off;
select * from reads('NR06');
commit;
set plan on;
-- N07: three branches
select 'N07' q, count(*) c, sum(u.v) s from (select k, v from a union all select k, v from b
  union all select k, v from a where v = 3) u join t on t.id = u.k where t.grp = 7;
set plan off;
select * from reads('NR07');
commit;
set plan on;
-- N08: UNION without ALL (a derived table with DISTINCT)
select 'N08' q, count(*) c, sum(u.v) s from (select k, d, c, v from a union select k, d, c, v from b) u
  join t on t.id = u.k where t.grp = 7;
set plan off;
select * from reads('NR08');
commit;
set plan on;
-- N10: a left join of the table to the union
select 'N10' q, count(*) c, sum(u.v) s from t left join (select k, d, c, v from a union all select k, d, c, v from b) u on u.k = t.id where t.grp = 7;
set plan off;
select * from reads('NR10');
commit;
set plan on;
-- N11: the key of a branch is an expression
select 'N11' q, count(*) c, sum(u.v) s from (select k + 0 as k, v from a union all select k, v from b) u
  join t on t.id = u.k where t.grp = 7;
set plan off;
select * from reads('NR11');
commit;
set plan on;
-- N12: the rows of the union with a NULL key do not match
select 'N12' q, count(*) c, count(u.k) s from (select k, d, c, v from a union all select k, d, c, v from b) u join t on t.id = u.k where t.grp in (7, 8);
set plan off;
select * from reads('NR12');
commit;
set plan on;
-- N13: GROUP BY above the join (two rows)
select 'N13' q, t.grp x, count(*) c, sum(u.v) s from (select k, d, c, v from a union all select k, d, c, v from b) u join t on t.id = u.k
  where t.grp in (7, 8) group by t.grp order by t.grp;
set plan off;
select * from reads('NR13');
commit;
set plan on;
-- N14: the form of DSB 054: DISTINCT, three tables, a condition of a column of the union
select 'N14' q, count(*) c, sum(id) s from (select distinct c.id, c.x from (select k, d, c, v from a union all select k, d, c, v from b) u, t, d, c
  where u.k = t.id and u.d = d.id and u.c = c.id and t.grp = 7 and d.x < 4 and u.v between 5 and 35);
set plan off;
select * from reads('NR14');
commit;
set plan on;
-- N15: the same join in PSQL, the condition of the table uses a variable
set term ^;
execute block returns (q varchar(10), c int, s bigint) as
  declare g int = 7;
begin
  q = 'N15';
  select count(*), sum(u.v) from (select k, d, c, v from a union all select k, d, c, v from b) u
    join t on t.id = u.k where t.grp = :g into :c, :s;
  suspend;
end^
set term ;^
set plan off;
select * from reads('NR15');
commit;
set plan on;
-- N16: a view with UNION ALL
select 'N16' q, count(*) c, sum(u.v) s from vu u join t on t.id = u.k where t.grp = 7;
set plan off;
select * from reads('NR16');
commit;
set plan on;
-- N17: two unions in one join
select 'N17' q, count(*) c, sum(u.v + w.v) s from (select k, d, c, v from a union all select k, d, c, v from b) u
  join (select k, v from x union all select k, v from x where v = 1) w on w.k = u.k
  join t on t.id = u.k where t.grp = 7;
set plan off;
select * from reads('NR17');
commit;
set plan on;
-- N18: ORDER BY the key of the table (the first 3 rows)
select first 3 'N18' q, t.id x, u.v c, u.d s from (select k, d, c, v from a union all select k, d, c, v from b) u join t on t.id = u.k
  where t.grp = 7 order by t.id, u.v, u.d;
set plan off;
select * from reads('NR18');
commit;
set plan on;
-- N19: the table is read through its primary key
select 'N19' q, count(*) c, sum(u.v) s from (select k, d, c, v from a union all select k, d, c, v from b) u join t on t.id = u.k where t.id between 10 and 12;
set plan off;
select * from reads('NR19');
commit;
drop database;
