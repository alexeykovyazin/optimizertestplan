-- Test 108: the fixes after the review of the optimizer notes 4.95, 4.97 and 4.98 (the note 4.100).
-- The alias "tstrv9": ExtendedStatistics, ShowExplainCardinality, SubQueryConversion.
--
-- D: DISTINCT inside a semi- or an anti-join (4.97). The condition of the join reads a column of the DISTINCT
--    list through an expression that tells equal values apart, or the record key. Every query prints its tag,
--    COUNT(*) and the expected count; the query with the tag ending in "r" is the same one without DISTINCT.
--    Before the fixes D1, D2, D3 and D4 returned 1.
-- M: the method of a semi- or an anti-join by the cost (4.98).
--    M1, M2 - a key of two columns, an index on the first one (10 values): the hash join; before the fixes the
--    nested loops with a bitmap of 5000 keys for every row of L2 (4990319 fetches against 53685).
--    M3 - a lookup by a primary key: the hash join for all the rows.
--    M4 - the same with OPTIMIZE FOR FIRST ROWS: the nested loops; before the fixes the hash join.
-- H: the keys of a hash join (4.95). H1 - two equalities, an index on every column, the index on Y has 3 values:
--    the retrieval leaves it out, and both equalities stay the keys, "Hash Join (inner) (keys: 2"; before the
--    fixes "keys: 1" and the second equality in a Filter above the join.
-- C: the cost of the plan nodes in EXPLAIN (4.95). In every "(cost=first..whole)" the first row is not above
--    the whole. Before the fixes: C1 "Table T0 Access By ID (cost=13.40..9.80)", C2 "(cost=13.40..8.80)",
--    C3 "Table T1 Full Scan (cost=3.00..2.00)", C4 the bitmap retrieval under the sort "(cost=10.0K..10.3K)"
--    (the price of 100000 keys of the dropped navigation; "(cost=12.10..317.21)" without ORDER BY, C5),
--    C6 the navigation under a bitmap "(cost=9.60..10.4K)" with the bitmap of 12.10 not in the first row.
set bail off;
create database 'tstrv9' user SYSDBA default character set utf8;
create table dt (a varchar(10) character set utf8 collate unicode_ci);
create table df (n int);
create table db (a varchar(10));
create table dfb (n int);
create table dk (a int);
create table dfk (k varchar(8) character set octets);
create table di (a int, b int);
create table dfi (n int);
create table t2 (id int not null primary key, a int, b int);
create table l2 (id int not null primary key, a int, b int);
create table p (id int not null primary key);
create table c (id int not null primary key, pid int);
create table t0 (a int);
create table t1 (a int);
create table t (i int, a int, b int);
create table h1 (id int not null, x int, y int);
create table h2 (id int not null, x int, y int);
commit;
insert into dt values ('abc'); insert into dt values ('ABC');
insert into df values (97); insert into df values (65);
insert into db values ('a'); insert into db values ('a  ');
insert into dfb values (1); insert into dfb values (3);
insert into dk values (1); insert into dk values (1); insert into dk values (1);
insert into dfk select cast(rdb$db_key as varchar(8) character set octets) from dk;
insert into di values (1, 10); insert into di values (1, 20); insert into di values (2, 30);
insert into dfi values (1); insert into dfi values (2); insert into dfi values (3);
commit;
set term ^;
execute block as declare i int = 0; begin
  while (i < 50000) do begin insert into t2 values (:i, :i / 5000, :i); i = i + 1; end
  i = 0;
  while (i < 2000) do begin insert into l2 values (:i, (:i * 25) / 5000, :i * 25); i = i + 1; end
  i = 0;
  while (i < 20000) do begin insert into p values (:i); i = i + 1; end
  i = 0;
  while (i < 18000) do begin insert into c values (:i, :i); i = i + 1; end
  i = 0;
  while (i < 100000) do begin
    insert into t values (:i, mod(:i, 2000), mod(:i * 7919, 100003)); i = i + 1;
  end
  i = 0;
  while (i < 20000) do begin
    insert into h1 values (:i, mod(:i, 700), mod(:i, 3)); insert into h2 values (:i, mod(:i, 700), mod(:i, 3)); i = i + 1;
  end
end^
set term ;^
commit;
create index t2_a on t2 (a);
create index t0_a on t0 (a);
create index t1_a on t1 (a);
create index t_a on t (a);
create index t_b on t (b);
create index h1_x on h1 (x); create index h1_y on h1 (y);
create index h2_x on h2 (x); create index h2_y on h2 (y);
commit;
alter database add extended statistics;
commit;
alter database refresh statistics;
commit;

select 'D1' as tag, count(*), 2 as expected from df where exists (select distinct dt.a from dt where ascii_val(dt.a) = df.n);
select 'D1r' as tag, count(*), 2 as expected from df where exists (select dt.a from dt where ascii_val(dt.a) = df.n);
select 'D2' as tag, count(*), 0 as expected from df where not exists (select distinct dt.a from dt where ascii_val(dt.a) = df.n);
select 'D3' as tag, count(*), 2 as expected from dfb where exists (select distinct db.a from db where char_length(db.a) = dfb.n);
select 'D3r' as tag, count(*), 2 as expected from dfb where exists (select db.a from db where char_length(db.a) = dfb.n);
select 'D4' as tag, count(*), 3 as expected from dfk
  where exists (select distinct dk.a from dk where cast(dk.rdb$db_key as varchar(8) character set octets) = dfk.k);
select 'D5' as tag, count(*), 2 as expected from dfi where exists (select distinct di.a from di where di.a = dfi.n);
select 'D6' as tag, count(*), 1 as expected from dfi where not exists (select distinct di.a from di where di.a + 0 = dfi.n);
select 'D7' as tag, count(*), 1 as expected from dfi where exists (select distinct di.a from di where di.a = dfi.n and di.b > 25);

set explain on;
select 'D5p' as tag, count(*) from dfi where exists (select distinct di.a from di where di.a = dfi.n);
select 'D1p' as tag, count(*) from df where exists (select distinct dt.a from dt where ascii_val(dt.a) = df.n);
select 'M1' as tag, count(*), 2000 as expected from l2 where exists (select 1 from t2 where t2.a = l2.a and t2.b = l2.b);
select 'M2' as tag, count(*), 0 as expected from l2 where not exists (select 1 from t2 where t2.a = l2.a and t2.b = l2.b);
select 'M3' as tag, count(*), 18000 as expected from c where exists (select 1 from p where p.id = c.pid);
select 'H1' as tag, count(*), 10000 as expected from h1, h2 where h1.x = h2.x and h1.y = h2.y and h1.id < 1000;
set planonly on;
select c.id from c where exists (select 1 from p where p.id = c.pid) optimize for first rows;
set show_cost on;
select * from t0 order by a;
select * from t0 where a > 0 order by a;
select * from t1 where a = 1 or current_user = 'NOBODY';
select * from t where a = 5 order by b;
select * from t where a = 5;
select * from t where a = 5 plan (t order t_b index (t_a)) order by b;
set show_cost off;
set planonly off;
set explain off;
