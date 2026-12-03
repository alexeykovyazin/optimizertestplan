-- Test 104: a hash join with an empty hashed side. The optimizer note 4.85.
-- 1. An inner hash join and a hash semi-join give no row when a hashed side has no row to match (no row at
--    all, or NULL keys only). The join ends at once: the leading stream is not read further.
-- 2. The hashed sides are read before the leading stream is opened when the first row of the leading stream
--    costs more than the hashed sides (the leading stream is an aggregate, a sort or a hash join with
--    expensive sides). Then an empty hashed side leaves the leading stream unread.
-- The results must not change. The line READS after a query shows the records the attachment has read by a
-- full scan since the previous READS line: F (20 000 rows), D1 (100), D2 (200), G (3000).
-- The alias "tstsqc" must have SubQueryConversion = true in databases.conf (the queries 04, 05, 12, 13).
-- Expected READS (F / D1 / D2 / G), before the change -> after it:
--   01: 20000 / 100 / 0 / 0     -> 1 / 100 / 0 / 0        the hashed side is empty
--   02: 20000 / 0 / 200 / 0     -> 1 / 100 / 200 / 0      two joins, D2 is empty (D1 is read first: 100 rows)
--   03: 20000 / 100 / 0 / 0     -> 1 / 100 / 0 / 0        the keys of the hashed side are all NULL
--   04: 20000 / 100 / 0 / 0     -> 1 / 100 / 0 / 0        a semi-join
--   05, 06: 20000 / 100 / 0 / 0 (no change)               an anti-join and a left join return every row
--   07: 0 / 100 / 0 / 0 (no change)                       the leading stream D1 is empty, the aggregate is not read
--   08: 20000 / 100 / 0 / 0     -> 0 / 100 / 0 / 0        the leading stream is a sort: it is not opened
--   09: 20000 / 0 / 0 / 0 (no change)                     the leading stream is empty, D2 is not read
--   10: 20000 / 100 / 0 / 0 (no change)                   nothing is empty
--   11: 20000 / 100 / 0 / 0     -> 20000 / 1 / 0 / 0      the hashed aggregate is empty
--   12: 20000 / 100 / 0 / 0     -> 1 / 100 / 0 / 0        two semi-joins (the form of DSB 023)
--   13: 20000 / 100 / 0 / 3000  -> 0 / 100 / 0 / 0        the same: the empty side is read first, G is not read
--   14: 4000000 / 20000 / 200 / 0 -> 200 / 20000 / 200 / 0   the join runs for every row of D2
--   15: 40000 / 500 / 0 / 0     -> 20001 / 500 / 0 / 0    the same statement twice, D1 is empty only at first
--   16: 20000 / 100 / 0 / 0 (no change)
-- The counts: 01-04, 07-09, 11-13: 0; 05, 06: 20000; 10: 20000, 990000; 14: 200; 15: 0, then 200;
--   16: 200000.
-- Plans: 01, 03-06, 09, 16: HASH (F NATURAL, D1 or D2 NATURAL); 02: HASH (HASH (F, D2), D1);
--   07, 10, 11: HASH (D1 NATURAL, SORT (A F NATURAL)); 08: HASH (SORT (A F NATURAL), D1 NATURAL);
--   12: HASH (HASH (F, D1), SORT (G)); 13: HASH (HASH (F, SORT (G)), D1).
set bail off;
set names utf8;
create database 'tstsqc' user SYSDBA default character set utf8;
create table f (id int not null, k1 int, k2 int, nk int, v int);
create table d1 (id int not null, x int, nk int);
create table d2 (id int not null, x int);
create table g (k int, v int);
create table rd (tag varchar(10), n bigint);
commit;
set term ^;
execute block as
  declare i int = 1;
begin
  while (i <= 20000) do
  begin
    insert into f values (:i, mod(:i, 100) + 1, mod(:i, 200) + 1, iif(mod(:i, 10) = 0, null, mod(:i, 50)), mod(:i, 100));
    i = i + 1;
  end
  i = 1;
  while (i <= 100) do
  begin
    insert into d1 values (:i, mod(:i, 7), null);
    i = i + 1;
  end
  i = 1;
  while (i <= 200) do
  begin
    insert into d2 values (:i, mod(:i, 5));
    i = i + 1;
  end
  i = 1;
  while (i <= 3000) do
  begin
    insert into g values (mod(:i, 300) + 1, mod(:i, 11));
    i = i + 1;
  end
end^
-- the records of F, D1, D2 and G the attachment has read by a full scan since the previous call
create procedure reads (tag varchar(10)) returns (q varchar(10), f bigint, d1 bigint, d2 bigint, g bigint) as
  declare cur bigint;
  declare prev bigint;
  declare tb varchar(31);
  declare step int = 1;
begin
  q = tag;
  while (step <= 4) do
  begin
    tb = decode(step, 1, 'F', 2, 'D1', 3, 'D2', 'G');
    cur = null;
    prev = null;
    select r.mon$record_seq_reads
      from mon$attachments a
      join mon$table_stats ts on ts.mon$stat_id = a.mon$stat_id and ts.mon$stat_group = 1
      join mon$record_stats r on r.mon$stat_id = ts.mon$record_stat_id and r.mon$stat_group = ts.mon$stat_group
      where a.mon$attachment_id = current_connection and ts.mon$table_name = :tb
      into :cur;
    cur = coalesce(cur, 0);
    select n from rd where tag = :tb into :prev;
    delete from rd where tag = :tb;
    insert into rd values (:tb, :cur);
    if (step = 1) then f = cur - coalesce(prev, 0);
    if (step = 2) then d1 = cur - coalesce(prev, 0);
    if (step = 3) then d2 = cur - coalesce(prev, 0);
    if (step = 4) then g = cur - coalesce(prev, 0);
    step = step + 1;
  end
  suspend;
end^
set term ;^
commit;
select rdb$config_value from rdb$config where rdb$config_name = 'SubQueryConversion';
set list on;
select q from reads('R00');
commit;
set plan on;
-- 01: an inner join, the hashed side is empty
select 'Q01' q, count(*) c from f join d1 on d1.id = f.k1 where d1.x < 0;
set plan off;
select * from reads('R01');
commit;
set plan on;
-- 02: two hashed sides, the second one is empty
select 'Q02' q, count(*) c from f join d1 on d1.id = f.k1 join d2 on d2.id = f.k2 where d2.x < 0;
set plan off;
select * from reads('R02');
commit;
set plan on;
-- 03: the keys of the hashed side are all NULL
select 'Q03' q, count(*) c from f join d1 on d1.nk = f.k1;
set plan off;
select * from reads('R03');
commit;
set plan on;
-- 04: a semi-join, the hashed side is empty
select 'Q04' q, count(*) c from f where exists (select 1 from d1 where d1.id = f.k1 and d1.x < 0);
set plan off;
select * from reads('R04');
commit;
set plan on;
-- 05: an anti-join, the hashed side is empty: every row of F
select 'Q05' q, count(*) c from f where not exists (select 1 from d1 where d1.id = f.k1 and d1.x < 0);
set plan off;
select * from reads('R05');
commit;
set plan on;
-- 06: a left join, the hashed side is empty: every row of F
select 'Q06' q, count(*) c from f left join d1 on d1.id = f.k1 and d1.x < 0;
set plan off;
select * from reads('R06');
commit;
set plan on;
-- 07: the leading stream is an aggregate, the hashed side is empty
select 'Q07' q, count(*) c from (select id, k1, sum(v) s from f group by id, k1) a join d1 on d1.id = a.k1 where d1.x < 0;
set plan off;
select * from reads('R07');
commit;
set plan on;
-- 08: the leading stream is a sort, the hashed side is empty
select 'Q08' q, count(*) c from (select first 15000 k1 from f order by v, id) a join d1 on d1.id = a.k1 where d1.x < 0;
set plan off;
select * from reads('R08');
commit;
set plan on;
-- 09: the leading stream is empty: the hashed side is not read
select 'Q09' q, count(*) c from f join d2 on d2.id = f.k2 where f.v < 0;
set plan off;
select * from reads('R09');
commit;
set plan on;
-- 10: the leading stream is an aggregate, nothing is empty
select 'Q10' q, count(*) c, sum(s) s from (select id, k1, sum(v) s from f group by id, k1) a join d1 on d1.id = a.k1;
set plan off;
select * from reads('R10');
commit;
set plan on;
-- 11: the leading aggregate is empty, the hashed side is not
select 'Q11' q, count(*) c from (select id, k1, sum(v) s from f where v < 0 group by id, k1) a join d1 on d1.id = a.k1;
set plan off;
select * from reads('R11');
commit;
set plan on;
-- 12: two semi-joins (the form of DSB 023): one inner side is an aggregate over G, the other one is empty
select 'Q12' q, count(*) c from f
  where f.k2 in (select k from g group by k having sum(v) > 0)
    and f.k1 in (select id from d1 where x < 0);
set plan off;
select * from reads('R12');
commit;
set plan on;
-- 13: the same, the conditions in the other order
select 'Q13' q, count(*) c from f
  where f.k1 in (select id from d1 where x < 0)
    and f.k2 in (select k from g group by k having sum(v) > 0);
set plan off;
select * from reads('R13');
commit;
set plan on;
-- 14: the join inside a sub-query: it runs for every row of D2 and is empty every time
select 'Q14' q, count(*) c from d2
  where (select count(*) from f join d1 on d1.id = f.k1 where d1.x < 0 and f.k2 = d2.id) = 0;
set plan off;
select * from reads('R14');
commit;
-- 15: the same statement twice: the hashed side is empty at first, then it has one row
set term ^;
execute block returns (q varchar(10), run int, c int) as
begin
  q = 'Q15';
  run = 1;
  while (run <= 2) do
  begin
    select count(*) from f join d1 on d1.id = f.k1 where d1.x < 0 into :c;
    suspend;
    update d1 set x = -1 where id = 7;
    run = run + 1;
  end
  update d1 set x = mod(id, 7) where id = 7;
end^
set term ;^
select * from reads('R15');
commit;
set plan on;
-- 16: the key is IS NOT DISTINCT FROM: the NULL keys of the hashed side match the NULL keys of F
select 'Q16' q, count(*) c from f join d1 on d1.nk is not distinct from f.nk;
set plan off;
select * from reads('R16');
rollback;
drop database;
