-- Test 102: a correlated scalar sub-query keeps its results by the values of the outer fields and has a
-- grouped form. The optimizer note 4.83. The setting SubQueryResultCache (true by default, works with
-- SubQueryConversion = true).
-- The aliases: "tstsqrc" (SubQueryConversion = true) and "tstsqrcoff" (SubQueryConversion = true,
-- SubQueryResultCache = false). Every alias gets a database of its own with the same data.
-- T has 2000 rows, D has 400 rows and no index, D2 has 5000 rows and a primary key.
-- Every query Cnn (the cache is on) must return the same values as the query Nnn (the cache is off).
-- After a query the line READS shows how many records of D (D2 for 04 and 12, T for 15) the attachment has
-- read by a full scan (by the index for 04 and 12) since the previous READS line.
-- Expected READS, the cache on / off:
--   01, 02, 03, 05, 16, 17, 18, 21, 23: 800 / 800 000 - one execution row by row and one grouped pass;
--   04: 19 / 1881; 06: 20 000 / 800 000 (50 values, no grouped form: an inequality);
--   19: 8400 / 800 000 (COUNT: the cache only, 21 values);
--   07 (RAND), 08 (GEN_ID), 09 (a variable): 800 000 / 800 000 - no cache;
--   10: 1650 / 1650 and the error "multiple rows in singleton select" in both databases;
--   11: 2400 / 1 600 800 - the second run of the loop sees the changed D: the cache lives for one open of the
--       cursor (CNT is 633, then 99);
--   12: 4999 / 4999 - the keys do not repeat, the cache switches itself off;
--   13: 800 / 600 000; 14: 800 800 / 13 504 000 (the outer sub-query holds a nested one and is not cached);
--   15: 6000 / 296 000 (a CTE with two references: the main query, one execution, one grouped pass);
--   20: 8800 / 800 000 - the grouped pass fails with a division by zero in the group K = 25 no row asks for, its
--       results are dropped (the note 4.87; 2400 before it, the groups read before the error stayed), the
--       sub-query runs row by row with the cache: once for every value of the key;
--   22: 800 / 119 600 - the keys do not repeat, the grouped pass serves all of them.
-- 23: the detailed plan shows "Sub-query (cached, grouped on demand)" and "Sub-query (invariant) (grouped form)"
-- with the cache and a plain "Sub-query" without it.
set bail off;
set names utf8;
create database 'tstsqrc' user SYSDBA default character set utf8;
create table t (id int not null primary key, k int, s varchar(10), v int);
create table d (k int, s varchar(10), x int);
create table d2 (id int not null primary key, name varchar(20));
create table rd (tag varchar(10), n bigint);
create sequence g;
commit;
set term ^;
execute block as
  declare i int;
begin
  i = 1;
  while (i <= 2000) do
  begin
    insert into t values (:i, iif(mod(:i, 97) = 0, null, mod(:i, 20)), 'S' || mod(:i, 7), mod(:i * 7, 50));
    i = i + 1;
  end
  i = 1;
  while (i <= 400) do
  begin
    insert into d values (5 + mod(:i, 25), 'S' || mod(:i, 5), mod(:i * 3, 60));
    i = i + 1;
  end
  i = 1;
  while (i <= 5000) do
  begin
    insert into d2 values (:i, 'N' || :i);
    i = i + 1;
  end
end^
-- the records of the table TBL the attachment has read since the previous call (IDX = 1: by an index);
-- every call starts the count of D, D2 and T anew
create procedure reads (tag varchar(10), tbl varchar(31), idx smallint) returns (q varchar(10), reads bigint) as
  declare cur bigint;
  declare prev bigint;
  declare tb varchar(31);
  declare ix smallint;
  declare step int = 1;
begin
  q = tag;
  while (step <= 3) do
  begin
    tb = decode(step, 1, 'D', 2, 'D2', 'T');
    ix = iif(step = 2, 1, 0);
    cur = null;
    prev = null;
    select iif(:ix = 1, r.mon$record_idx_reads, r.mon$record_seq_reads)
      from mon$attachments a
      join mon$table_stats ts on ts.mon$stat_id = a.mon$stat_id and ts.mon$stat_group = 1
      join mon$record_stats r on r.mon$stat_id = ts.mon$record_stat_id and r.mon$stat_group = ts.mon$stat_group
      where a.mon$attachment_id = current_connection and ts.mon$table_name = :tb
      into :cur;
    cur = coalesce(cur, 0);
    select n from rd where tag = :tb into :prev;
    delete from rd where tag = :tb;
    insert into rd values (:tb, :cur);
    if (tb = tbl) then
      reads = cur - coalesce(prev, 0);
    step = step + 1;
  end
  suspend;
end^
set term ;^
commit;
set list on;
select q, reads from reads('C00', 'D', 0);
commit;
select 'C01' as q, count(*) as cnt, sum(v) as sv from t where v > (select avg(x) from d where d.k = t.k);
commit;
select q, reads from reads('C01', 'D', 0);
commit;
select 'C02' as q, count(*) as cnt, sum(v) as sv from t where v >= (select min(x) + 20 from d where d.s = t.s);
commit;
select q, reads from reads('C02', 'D', 0);
commit;
select 'C03' as q, sum(coalesce((select max(x) from d where d.k = t.k and d.s = t.s), -1)) as sm from t;
commit;
select q, reads from reads('C03', 'D', 0);
commit;
select 'C04' as q, count(*) as cnt, min(nm) as mn, max(nm) as mx from (select (select d2.name from d2 where d2.id = t.k) as nm from t);
commit;
select q, reads from reads('C04', 'D2', 1);
commit;
select 'C05' as q, count(*) as cnt, sum(v) as sv from t where v > (select avg(x) from d where d.k = t.k + 1);
commit;
select q, reads from reads('C05', 'D', 0);
commit;
select 'C06' as q, sum((select count(*) from d where d.x < t.v)) as sm from t;
commit;
select q, reads from reads('C06', 'D', 0);
commit;
select 'C07' as q, count(*) as cnt from t where v > (select avg(x) from d where d.k = t.k and rand() >= 0);
commit;
select q, reads from reads('C07', 'D', 0);
commit;
select 'C08' as q, count(*) as cnt from t where v > (select avg(x) from d where d.k = t.k and gen_id(g, 0) = 0);
commit;
select q, reads from reads('C08', 'D', 0);
commit;
set term ^;
execute block returns (q varchar(10), cnt int) as
  declare lim int = 10;
begin
  q = 'C09';
  select count(*) from t where v > (select avg(x) from d where d.k = t.k and d.x > :lim) into :cnt;
  suspend;
end^
set term ;^
commit;
select q, reads from reads('C09', 'D', 0);
commit;
select 'C10' as q, count(*) as cnt from t where v > (select x from d where d.k = t.k);
commit;
select q, reads from reads('C10', 'D', 0);
commit;
set term ^;
execute block returns (q varchar(10), i int, cnt int) as
begin
  q = 'C11';
  i = 1;
  while (i <= 2) do
  begin
    select count(*) from t where v > (select avg(x) from d where d.k = t.k) into :cnt;
    suspend;
    update d set x = x + 20;
    i = i + 1;
  end
end^
set term ;^
rollback;
commit;
select q, reads from reads('C11', 'D', 0);
commit;
select 'C12' as q, count(*) as cnt, min(nm) as mn, max(nm) as mx from (select (select d2.name from d2 where d2.id = b.id + 1) as nm from d2 b);
commit;
select q, reads from reads('C12', 'D2', 1);
commit;
select 'C13' as q, count(*) as cnt, sum(coalesce((select max(x) from d where d.k = t.k), 0)) as sm from d2 left join t on t.id = d2.id * 3 where d2.id <= 1500;
commit;
select q, reads from reads('C13', 'D', 0);
commit;
select 'C14' as q, count(*) as cnt from t where v > (select avg(x) from d where d.k = t.k and d.x <= (select max(x) from d dd where dd.s = t.s));
commit;
select q, reads from reads('C14', 'D', 0);
commit;
with c as (select k, s, sum(v) as sv from t group by k, s) select 'C15' as q, count(*) as cnt, sum(sv) as ssv from c c1 where c1.sv > (select avg(c2.sv) * 1.05 from c c2 where c2.k = c1.k);
commit;
select q, reads from reads('C15', 'T', 0);
commit;
select 'C16' as q, count(*) as cnt from t where exists (select 1 from d2 where d2.id = t.id and d2.id > (select avg(x) from d where d.k = t.k));
commit;
select q, reads from reads('C16', 'D', 0);
commit;
select 'C17' as q, count(*) as cnt, sum(v) as sv from t where v > (select avg(x) from d where d.k = cast(t.k as bigint) * 1);
commit;
select q, reads from reads('C17', 'D', 0);
commit;
select 'C18' as q, count(*) as cnt, sum(v) as sv from t where v >= (select min(x) + 20 from d where d.s = cast(t.s as char(12)));
commit;
select q, reads from reads('C18', 'D', 0);
commit;
select 'C19' as q, count(*) as cnt, sum(v) as sv from t where v > (select count(*) from d where d.k = t.k);
commit;
select q, reads from reads('C19', 'D', 0);
commit;
select 'C20' as q, count(*) as cnt, sum(v) as sv from t where v > (select max(100 / (d.k - 25)) from d where d.k = t.k);
commit;
select q, reads from reads('C20', 'D', 0);
commit;
select 'C21' as q, count(*) as cnt, sum(v) as sv from t where v < (select max(x) from d where d.k = t.k and d.s = t.s);
commit;
select q, reads from reads('C21', 'D', 0);
commit;
select 'C22' as q, count(*) as cnt, sum(b.id) as sid from d2 b where b.id < 300 and b.id > (select max(x) * 6 from d where d.k = b.id - 280);
commit;
select q, reads from reads('C22', 'D', 0);
commit;
set explain on;
select 'C23' as q, count(*) as cnt from t where v > (select avg(x) * 1.2 from d where d.k = t.k and d.x > 3);
set explain off;
set plan off;
commit;
select q, reads from reads('C23', 'D', 0);
commit;
create database 'tstsqrcoff' user SYSDBA default character set utf8;
create table t (id int not null primary key, k int, s varchar(10), v int);
create table d (k int, s varchar(10), x int);
create table d2 (id int not null primary key, name varchar(20));
create table rd (tag varchar(10), n bigint);
create sequence g;
commit;
set term ^;
execute block as
  declare i int;
begin
  i = 1;
  while (i <= 2000) do
  begin
    insert into t values (:i, iif(mod(:i, 97) = 0, null, mod(:i, 20)), 'S' || mod(:i, 7), mod(:i * 7, 50));
    i = i + 1;
  end
  i = 1;
  while (i <= 400) do
  begin
    insert into d values (5 + mod(:i, 25), 'S' || mod(:i, 5), mod(:i * 3, 60));
    i = i + 1;
  end
  i = 1;
  while (i <= 5000) do
  begin
    insert into d2 values (:i, 'N' || :i);
    i = i + 1;
  end
end^
-- the records of the table TBL the attachment has read since the previous call (IDX = 1: by an index);
-- every call starts the count of D, D2 and T anew
create procedure reads (tag varchar(10), tbl varchar(31), idx smallint) returns (q varchar(10), reads bigint) as
  declare cur bigint;
  declare prev bigint;
  declare tb varchar(31);
  declare ix smallint;
  declare step int = 1;
begin
  q = tag;
  while (step <= 3) do
  begin
    tb = decode(step, 1, 'D', 2, 'D2', 'T');
    ix = iif(step = 2, 1, 0);
    cur = null;
    prev = null;
    select iif(:ix = 1, r.mon$record_idx_reads, r.mon$record_seq_reads)
      from mon$attachments a
      join mon$table_stats ts on ts.mon$stat_id = a.mon$stat_id and ts.mon$stat_group = 1
      join mon$record_stats r on r.mon$stat_id = ts.mon$record_stat_id and r.mon$stat_group = ts.mon$stat_group
      where a.mon$attachment_id = current_connection and ts.mon$table_name = :tb
      into :cur;
    cur = coalesce(cur, 0);
    select n from rd where tag = :tb into :prev;
    delete from rd where tag = :tb;
    insert into rd values (:tb, :cur);
    if (tb = tbl) then
      reads = cur - coalesce(prev, 0);
    step = step + 1;
  end
  suspend;
end^
set term ;^
commit;
set list on;
select q, reads from reads('N00', 'D', 0);
commit;
select 'N01' as q, count(*) as cnt, sum(v) as sv from t where v > (select avg(x) from d where d.k = t.k);
commit;
select q, reads from reads('N01', 'D', 0);
commit;
select 'N02' as q, count(*) as cnt, sum(v) as sv from t where v >= (select min(x) + 20 from d where d.s = t.s);
commit;
select q, reads from reads('N02', 'D', 0);
commit;
select 'N03' as q, sum(coalesce((select max(x) from d where d.k = t.k and d.s = t.s), -1)) as sm from t;
commit;
select q, reads from reads('N03', 'D', 0);
commit;
select 'N04' as q, count(*) as cnt, min(nm) as mn, max(nm) as mx from (select (select d2.name from d2 where d2.id = t.k) as nm from t);
commit;
select q, reads from reads('N04', 'D2', 1);
commit;
select 'N05' as q, count(*) as cnt, sum(v) as sv from t where v > (select avg(x) from d where d.k = t.k + 1);
commit;
select q, reads from reads('N05', 'D', 0);
commit;
select 'N06' as q, sum((select count(*) from d where d.x < t.v)) as sm from t;
commit;
select q, reads from reads('N06', 'D', 0);
commit;
select 'N07' as q, count(*) as cnt from t where v > (select avg(x) from d where d.k = t.k and rand() >= 0);
commit;
select q, reads from reads('N07', 'D', 0);
commit;
select 'N08' as q, count(*) as cnt from t where v > (select avg(x) from d where d.k = t.k and gen_id(g, 0) = 0);
commit;
select q, reads from reads('N08', 'D', 0);
commit;
set term ^;
execute block returns (q varchar(10), cnt int) as
  declare lim int = 10;
begin
  q = 'N09';
  select count(*) from t where v > (select avg(x) from d where d.k = t.k and d.x > :lim) into :cnt;
  suspend;
end^
set term ;^
commit;
select q, reads from reads('N09', 'D', 0);
commit;
select 'N10' as q, count(*) as cnt from t where v > (select x from d where d.k = t.k);
commit;
select q, reads from reads('N10', 'D', 0);
commit;
set term ^;
execute block returns (q varchar(10), i int, cnt int) as
begin
  q = 'N11';
  i = 1;
  while (i <= 2) do
  begin
    select count(*) from t where v > (select avg(x) from d where d.k = t.k) into :cnt;
    suspend;
    update d set x = x + 20;
    i = i + 1;
  end
end^
set term ;^
rollback;
commit;
select q, reads from reads('N11', 'D', 0);
commit;
select 'N12' as q, count(*) as cnt, min(nm) as mn, max(nm) as mx from (select (select d2.name from d2 where d2.id = b.id + 1) as nm from d2 b);
commit;
select q, reads from reads('N12', 'D2', 1);
commit;
select 'N13' as q, count(*) as cnt, sum(coalesce((select max(x) from d where d.k = t.k), 0)) as sm from d2 left join t on t.id = d2.id * 3 where d2.id <= 1500;
commit;
select q, reads from reads('N13', 'D', 0);
commit;
select 'N14' as q, count(*) as cnt from t where v > (select avg(x) from d where d.k = t.k and d.x <= (select max(x) from d dd where dd.s = t.s));
commit;
select q, reads from reads('N14', 'D', 0);
commit;
with c as (select k, s, sum(v) as sv from t group by k, s) select 'N15' as q, count(*) as cnt, sum(sv) as ssv from c c1 where c1.sv > (select avg(c2.sv) * 1.05 from c c2 where c2.k = c1.k);
commit;
select q, reads from reads('N15', 'T', 0);
commit;
select 'N16' as q, count(*) as cnt from t where exists (select 1 from d2 where d2.id = t.id and d2.id > (select avg(x) from d where d.k = t.k));
commit;
select q, reads from reads('N16', 'D', 0);
commit;
select 'N17' as q, count(*) as cnt, sum(v) as sv from t where v > (select avg(x) from d where d.k = cast(t.k as bigint) * 1);
commit;
select q, reads from reads('N17', 'D', 0);
commit;
select 'N18' as q, count(*) as cnt, sum(v) as sv from t where v >= (select min(x) + 20 from d where d.s = cast(t.s as char(12)));
commit;
select q, reads from reads('N18', 'D', 0);
commit;
select 'N19' as q, count(*) as cnt, sum(v) as sv from t where v > (select count(*) from d where d.k = t.k);
commit;
select q, reads from reads('N19', 'D', 0);
commit;
select 'N20' as q, count(*) as cnt, sum(v) as sv from t where v > (select max(100 / (d.k - 25)) from d where d.k = t.k);
commit;
select q, reads from reads('N20', 'D', 0);
commit;
select 'N21' as q, count(*) as cnt, sum(v) as sv from t where v < (select max(x) from d where d.k = t.k and d.s = t.s);
commit;
select q, reads from reads('N21', 'D', 0);
commit;
select 'N22' as q, count(*) as cnt, sum(b.id) as sid from d2 b where b.id < 300 and b.id > (select max(x) * 6 from d where d.k = b.id - 280);
commit;
select q, reads from reads('N22', 'D', 0);
commit;
set explain on;
select 'N23' as q, count(*) as cnt from t where v > (select avg(x) * 1.2 from d where d.k = t.k and d.x > 3);
set explain off;
set plan off;
commit;
select q, reads from reads('N23', 'D', 0);
commit;
