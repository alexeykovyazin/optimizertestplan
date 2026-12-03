-- Test 106: the memory of the cache of the results of a correlated scalar sub-query. The optimizer note 4.87,
-- the setting SubQueryCacheMemory (64M by default; works with SubQueryConversion = true).
-- The aliases: "tstscm" (SubQueryConversion = true) and "tstscmlow" (SubQueryConversion = true,
-- SubQueryCacheMemory = 1M). Every alias gets a database of its own with the same data.
-- D has 80 000 rows and 40 000 values of K, no index. T has 2000 rows and 19 values of K (and NULL).
-- D2 has 60 000 rows and a primary key. T3 has 70 000 rows: 1000 values of K that repeat, then 50 000 values
-- that do not.
-- Every query Mnn must return the same values as the query Lnn.
-- The line READS after a query: the records of D the attachment has read by a full scan (DSEQ) and the records
-- of D2 it has read by the index (D2IDX) since the previous READS line.
-- Expected DSEQ, the default limit / the limit of 1 MB:
--   01, 02, 03, 04: 160 000 / 1 680 000. One execution row by row and one grouped pass of 40 000 groups by
--       default. With 1 MB the results of the pass do not fit: the pass is abandoned, its results are dropped
--       and the sub-query runs once for every value of K (the execution before the pass, the pass and 19
--       executions after it, 80 000 records each).
--   05 (a key of two columns, 80 000 groups): 160 000 / 10 800 000, one execution for every pair of values.
--   06 (COUNT: the cache only; D2IDX): the same number in both databases. With 1 MB the memory gets full on the
--       values that do not repeat, the results stored before serve on.
--   07: a BIGINT column compared with a DOUBLE PRECISION value. The values 9007199254740992 and
--       9007199254740993 of the column are equal as DOUBLE PRECISION: two groups have one key, the pass is
--       abandoned, the sub-query runs row by row. S must be 30 (the rows of both values) in both databases.
--       The build before the note 4.87 gives 20 for the rows 2 and 3: the result of one group.
set bail off;
set names utf8;
create database 'tstscm' user SYSDBA default character set utf8;
create table t (id int not null primary key, k int, k2 int, s varchar(12), v int);
create table d (k int, k2 int, s varchar(12), x int, name varchar(40));
create table d2 (id int not null primary key, x int);
create table t3 (id int not null primary key, k int);
create table t4 (id int not null primary key, kd double precision);
create table d4 (kb bigint, x int);
create table rd (tag varchar(10), n bigint);
commit;
set term ^;
execute block as
  declare i int = 1;
  declare m int;
begin
  while (i <= 80000) do
  begin
    m = mod(:i, 40000);
    insert into d values (:m + 1, mod(:i, 7), 'S' || (:m + 1), iif(:m = 4, null, mod(:i * 7, 1000)),
      'N' || mod(:i * 13, 5000));
    i = i + 1;
  end
  i = 1;
  while (i <= 2000) do
  begin
    m = mod(:i, 20);
    m = case :m when 0 then 5 when 1 then 50000 when 2 then null else :m * 1999 + 1 end;
    insert into t values (:i, :m, mod(:i, 7), 'S' || :m, mod(:i * 37, 1000));
    i = i + 1;
  end
  i = 1;
  while (i <= 60000) do
  begin
    insert into d2 values (:i, mod(:i, 10));
    i = i + 1;
  end
  i = 1;
  while (i <= 70000) do
  begin
    insert into t3 values (:i, iif(:i <= 20000, mod(:i, 1000) + 1, :i - 10000));
    i = i + 1;
  end
end^
-- the records the attachment has read since the previous call: D by a full scan, D2 by an index
create procedure reads (tag varchar(10)) returns (q varchar(10), dseq bigint, d2idx bigint) as
  declare cur bigint;
  declare prev bigint;
  declare step int = 1;
begin
  q = tag;
  while (step <= 2) do
  begin
    cur = null;
    prev = null;
    select iif(:step = 1, r.mon$record_seq_reads, r.mon$record_idx_reads)
      from mon$attachments a
      join mon$table_stats ts on ts.mon$stat_id = a.mon$stat_id and ts.mon$stat_group = 1
      join mon$record_stats r on r.mon$stat_id = ts.mon$record_stat_id and r.mon$stat_group = ts.mon$stat_group
      where a.mon$attachment_id = current_connection and ts.mon$table_name = iif(:step = 1, 'D', 'D2')
      into :cur;
    cur = coalesce(cur, 0);
    select n from rd where tag = 'S' || :step into :prev;
    delete from rd where tag = 'S' || :step;
    insert into rd values ('S' || :step, :cur);
    if (step = 1) then dseq = cur - coalesce(prev, 0);
    if (step = 2) then d2idx = cur - coalesce(prev, 0);
    step = step + 1;
  end
  suspend;
end^
set term ;^
insert into t4 values (1, 3e0);
insert into t4 values (2, 9007199254740992e0);
insert into t4 values (3, 9007199254740992e0);
insert into d4 values (3, 5);
insert into d4 values (3, 6);
insert into d4 values (9007199254740992, 10);
insert into d4 values (9007199254740993, 20);
commit;
select rdb$config_value from rdb$config where rdb$config_name = 'SubQueryCacheMemory';
set list on;
select q from reads('MR00');
commit;
set plan on;
-- M01: AVG, 40 000 groups in the grouped pass
select 'M01' q, count(*) c, sum(t.v) s from t
  where t.v > (select avg(d.x) from d where d.k = t.k);
set plan off;
select * from reads('MR01');
commit;
set plan on;
-- M02: SUM in the select list: a group of NULLs (K = 5), a value with no rows (K = 50000), a NULL value
select 'M02' q, count(*) c, sum(r) s, count(r) x from
  (select (select sum(d.x) from d where d.k = t.k) r from t);
set plan off;
select * from reads('MR02');
commit;
set plan on;
-- M03: a VARCHAR result
select 'M03' q, count(r) c, sum(char_length(r)) s, min(r) || '-' || max(r) x from
  (select (select max(d.name) from d where d.k = t.k) r from t);
set plan off;
select * from reads('MR03');
commit;
set plan on;
-- M04: a VARCHAR key
select 'M04' q, count(r) c, sum(r) s from
  (select (select min(d.x) from d where d.s = t.s) r from t);
set plan off;
select * from reads('MR04');
commit;
set plan on;
-- M05: a key of two columns, 80 000 groups
select 'M05' q, count(r) c, sum(r) s from
  (select (select sum(d.x) from d where d.k = t.k and d.k2 = t.k2) r from t);
set plan off;
select * from reads('MR05');
commit;
set plan on;
-- M06: COUNT (the cache only): 1000 values that repeat, then 50 000 values that do not
select 'M06' q, count(*) c, sum((select count(*) from d2 where d2.id = t3.k)) s from t3;
set plan off;
select * from reads('MR06');
commit;
set plan on;
-- M07: two values of a BIGINT column are equal as DOUBLE PRECISION (three rows)
select 'M07' q, t4.id x, (select sum(d4.x) from d4 where d4.kb = t4.kd) s from t4 order by t4.id;
set plan off;
select * from reads('MR07');
commit;
drop database;
create database 'tstscmlow' user SYSDBA default character set utf8;
create table t (id int not null primary key, k int, k2 int, s varchar(12), v int);
create table d (k int, k2 int, s varchar(12), x int, name varchar(40));
create table d2 (id int not null primary key, x int);
create table t3 (id int not null primary key, k int);
create table t4 (id int not null primary key, kd double precision);
create table d4 (kb bigint, x int);
create table rd (tag varchar(10), n bigint);
commit;
set term ^;
execute block as
  declare i int = 1;
  declare m int;
begin
  while (i <= 80000) do
  begin
    m = mod(:i, 40000);
    insert into d values (:m + 1, mod(:i, 7), 'S' || (:m + 1), iif(:m = 4, null, mod(:i * 7, 1000)),
      'N' || mod(:i * 13, 5000));
    i = i + 1;
  end
  i = 1;
  while (i <= 2000) do
  begin
    m = mod(:i, 20);
    m = case :m when 0 then 5 when 1 then 50000 when 2 then null else :m * 1999 + 1 end;
    insert into t values (:i, :m, mod(:i, 7), 'S' || :m, mod(:i * 37, 1000));
    i = i + 1;
  end
  i = 1;
  while (i <= 60000) do
  begin
    insert into d2 values (:i, mod(:i, 10));
    i = i + 1;
  end
  i = 1;
  while (i <= 70000) do
  begin
    insert into t3 values (:i, iif(:i <= 20000, mod(:i, 1000) + 1, :i - 10000));
    i = i + 1;
  end
end^
-- the records the attachment has read since the previous call: D by a full scan, D2 by an index
create procedure reads (tag varchar(10)) returns (q varchar(10), dseq bigint, d2idx bigint) as
  declare cur bigint;
  declare prev bigint;
  declare step int = 1;
begin
  q = tag;
  while (step <= 2) do
  begin
    cur = null;
    prev = null;
    select iif(:step = 1, r.mon$record_seq_reads, r.mon$record_idx_reads)
      from mon$attachments a
      join mon$table_stats ts on ts.mon$stat_id = a.mon$stat_id and ts.mon$stat_group = 1
      join mon$record_stats r on r.mon$stat_id = ts.mon$record_stat_id and r.mon$stat_group = ts.mon$stat_group
      where a.mon$attachment_id = current_connection and ts.mon$table_name = iif(:step = 1, 'D', 'D2')
      into :cur;
    cur = coalesce(cur, 0);
    select n from rd where tag = 'S' || :step into :prev;
    delete from rd where tag = 'S' || :step;
    insert into rd values ('S' || :step, :cur);
    if (step = 1) then dseq = cur - coalesce(prev, 0);
    if (step = 2) then d2idx = cur - coalesce(prev, 0);
    step = step + 1;
  end
  suspend;
end^
set term ;^
insert into t4 values (1, 3e0);
insert into t4 values (2, 9007199254740992e0);
insert into t4 values (3, 9007199254740992e0);
insert into d4 values (3, 5);
insert into d4 values (3, 6);
insert into d4 values (9007199254740992, 10);
insert into d4 values (9007199254740993, 20);
commit;
select rdb$config_value from rdb$config where rdb$config_name = 'SubQueryCacheMemory';
set list on;
select q from reads('LR00');
commit;
set plan on;
-- L01: AVG, 40 000 groups in the grouped pass
select 'L01' q, count(*) c, sum(t.v) s from t
  where t.v > (select avg(d.x) from d where d.k = t.k);
set plan off;
select * from reads('LR01');
commit;
set plan on;
-- L02: SUM in the select list: a group of NULLs (K = 5), a value with no rows (K = 50000), a NULL value
select 'L02' q, count(*) c, sum(r) s, count(r) x from
  (select (select sum(d.x) from d where d.k = t.k) r from t);
set plan off;
select * from reads('LR02');
commit;
set plan on;
-- L03: a VARCHAR result
select 'L03' q, count(r) c, sum(char_length(r)) s, min(r) || '-' || max(r) x from
  (select (select max(d.name) from d where d.k = t.k) r from t);
set plan off;
select * from reads('LR03');
commit;
set plan on;
-- L04: a VARCHAR key
select 'L04' q, count(r) c, sum(r) s from
  (select (select min(d.x) from d where d.s = t.s) r from t);
set plan off;
select * from reads('LR04');
commit;
set plan on;
-- L05: a key of two columns, 80 000 groups
select 'L05' q, count(r) c, sum(r) s from
  (select (select sum(d.x) from d where d.k = t.k and d.k2 = t.k2) r from t);
set plan off;
select * from reads('LR05');
commit;
set plan on;
-- L06: COUNT (the cache only): 1000 values that repeat, then 50 000 values that do not
select 'L06' q, count(*) c, sum((select count(*) from d2 where d2.id = t3.k)) s from t3;
set plan off;
select * from reads('LR06');
commit;
set plan on;
-- L07: two values of a BIGINT column are equal as DOUBLE PRECISION (three rows)
select 'L07' q, t4.id x, (select sum(d4.x) from d4 where d4.kb = t4.kd) s from t4 order by t4.id;
set plan off;
select * from reads('LR07');
commit;
drop database;
