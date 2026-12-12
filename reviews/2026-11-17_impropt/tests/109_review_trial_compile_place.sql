-- Test 109: the fixes after the review of the optimizer notes 4.101, 4.102, 4.103 and 4.104 (the note 4.105).
-- The same tables are made in three databases:
--   "tstrv10"   - SubQueryConversion: the reference results and the costs of the limiters;
--   "tstrv10sj" - SubQueryConversion, SpecialJoinOrderByCost (4.104);
--   "tstrv10te" - SubQueryConversion, TableExpressionJoinByCost (4.102, 4.103).
-- Every query prints its tag and its sums; the sums of a tag are the same in every database.
--
-- A: NOT EXISTS with a condition on the leading side alone (4.104). The condition is a part of the match, not
--    a filter of the leading side. Before the fixes, under SpecialJoinOrderByCost: A1 10 (1970), A2 0 (1959),
--    A3 32 (4882). A4, A5 - EXISTS of the same shape, for the control.
-- N: a chain of seven nested EXISTS over joins (4.102). Before the fixes, under TableExpressionJoinByCost:
--    "Too many Contexts of Relation/Procedure/Views. Maximum allowed is 256" - every copy of a sub-query made
--    copies of the sub-queries inside it.
-- P: an inner join with an aggregate in FROM and a condition with a PSQL variable (P1) or a parameter (P2) on a
--    column of the aggregate (4.103). Before the fixes, under TableExpressionJoinByCost: the server process
--    ended at the prepare (the copy of the condition got no pass1). P3 - the same with a literal.
-- C: the cost of the limiters in EXPLAIN (4.101). In every "(cost=first..whole)" the first row is not above the
--    whole. Before the fixes: C1 "First N Records (cost=7.00..5.00)", C2 "First N Records (cost=17.90..13.52)"
--    (a negative limit known at the prepare time).
-- W: the rows a limiter reads before its first row (4.101, 4.85): a sort under the limiter reads its input
--    whole. W1 - the leading side of the hash join is a sort under OFFSET, the hashed side has no rows: the
--    hashed side is read first and the sort is not run; "Fetches" 6471 before the fixes, 270 after.
--    W2 - the hashed side is a sort under FIRST, the leading side has no rows: the leading side is read first
--    and the sort is not run; "Fetches" 6265 before the fixes, 60 after.
set bail off;

create database 'tstrv10' user SYSDBA default character set utf8;
create table t1 (id int not null, a int, b int, n int);
create table t2 (id int not null, t1_id int, v int, k int);
create table t3 (id int not null, t2_id int, w int);
create table d (id int not null, nm varchar(10));
commit;
set term ^;
execute block as declare i int = 1; begin
  while (i <= 2000) do begin
    insert into t1 values (:i, mod(:i, 50), mod(:i, 7), iif(mod(:i, 10) = 0, null, mod(:i, 300)));
    i = i + 1;
  end
  i = 1;
  while (i <= 6000) do begin
    insert into t2 values (:i,
      case when mod(:i, 97) = 0 then null when :i <= 5000 then mod(:i * 7, 1500) + 1 else 2200 + mod(:i, 100) end,
      mod(:i, 13), iif(mod(:i, 11) = 0, null, mod(:i, 40)));
    i = i + 1;
  end
  i = 1;
  while (i <= 4000) do begin
    insert into t3 values (:i, mod(:i * 3, 7000) + 1, mod(:i, 50));
    i = i + 1;
  end
  i = 0;
  while (i < 50) do begin insert into d values (:i, 'n' || :i); i = i + 1; end
end^
set term ;^
commit;
alter table t1 add constraint t1_pk primary key (id);
alter table t2 add constraint t2_pk primary key (id);
alter table t3 add constraint t3_pk primary key (id);
alter table d add constraint d_pk primary key (id);
create index t2_t1 on t2 (t1_id);
create index t3_t2 on t3 (t2_id);
create index t1_a on t1 (a);
commit;

set heading off;
select 'A1', count(*) from t1 where not exists (select 1 from t2 where t2.t1_id = t1.id and t1.a = 3);
select 'A2', count(*) from t1 where not exists (select 1 from t2 where t2.v = t1.a and t2.v = t1.b);
select 'A3', count(*) from t1 join t2 on t2.t1_id = t1.id where not exists (select 1 from t3 where t3.t2_id = t2.id and t1.a = 3);
select 'A4', count(*) from t1 where exists (select 1 from t2 where t2.t1_id = t1.id and t1.a = 3);
select 'A5', count(*) from t1 join t2 on t2.t1_id = t1.id where exists (select 1 from t3 where t3.t2_id = t2.id and t1.a = 3);

select 'N1', count(*) from t1 where 1 = 1 and exists (select 1 from t2 x1 join t2 y1 on y1.id = x1.id where x1.t1_id = t1.id and exists (select 1 from t2 x2 join t2 y2 on y2.id = x2.id where x2.t1_id = x1.v and exists (select 1 from t2 x3 join t2 y3 on y3.id = x3.id where x3.t1_id = x2.v and exists (select 1 from t2 x4 join t2 y4 on y4.id = x4.id where x4.t1_id = x3.v and exists (select 1 from t2 x5 join t2 y5 on y5.id = x5.id where x5.t1_id = x4.v and exists (select 1 from t2 x6 join t2 y6 on y6.id = x6.id where x6.t1_id = x5.v and exists (select 1 from t2 x7 join t2 y7 on y7.id = x7.id where x7.t1_id = x6.v)))))));
set term ^;
execute block returns (tag varchar(5), n bigint) as declare v int = 2; begin
  select count(*) from t1, (select t1_id, count(*) c from t2 group by t1_id) g
  where g.t1_id = t1.id and g.c > :v into :n;
  tag = 'P1'; suspend;
  execute statement ('select count(*) from t1, (select t1_id, count(*) c from t2 group by t1_id) g ' ||
    'where g.t1_id = t1.id and g.c > ?') (:v) into :n;
  tag = 'P2'; suspend;
end^
set term ;^
select 'P3', count(*) from t1, (select t1_id, count(*) c from t2 group by t1_id) g where g.t1_id = t1.id and g.c > 2;

set show_cost on;
set explain on;
set planonly;
select 'C1' from rdb$database;
select * from t1 rows 5 to 2;
select 'C2' from rdb$database;
select * from t1 where exists (select first (0 - 1) 1 from t2 where t2.t1_id = t1.id);
select 'C3' from rdb$database;
select * from t1 order by b offset 2000 rows;
select 'C4' from rdb$database;
select count(*) from (select first 5 * from t1 order by b);
set planonly;
set show_cost off;
set explain off;
set plan off;

set stats on;
select 'W1', count(*) from (select * from t2 order by v offset 10 rows) q join d on d.id + 0 = q.t1_id and d.nm = 'none';
select 'W2', count(*) from (select * from d where nm = 'none' order by nm) l join (select first 5 * from t2 order by v) q on q.t1_id = l.id;
set stats off;

commit;

create database 'tstrv10sj' user SYSDBA default character set utf8;
create table t1 (id int not null, a int, b int, n int);
create table t2 (id int not null, t1_id int, v int, k int);
create table t3 (id int not null, t2_id int, w int);
create table d (id int not null, nm varchar(10));
commit;
set term ^;
execute block as declare i int = 1; begin
  while (i <= 2000) do begin
    insert into t1 values (:i, mod(:i, 50), mod(:i, 7), iif(mod(:i, 10) = 0, null, mod(:i, 300)));
    i = i + 1;
  end
  i = 1;
  while (i <= 6000) do begin
    insert into t2 values (:i,
      case when mod(:i, 97) = 0 then null when :i <= 5000 then mod(:i * 7, 1500) + 1 else 2200 + mod(:i, 100) end,
      mod(:i, 13), iif(mod(:i, 11) = 0, null, mod(:i, 40)));
    i = i + 1;
  end
  i = 1;
  while (i <= 4000) do begin
    insert into t3 values (:i, mod(:i * 3, 7000) + 1, mod(:i, 50));
    i = i + 1;
  end
  i = 0;
  while (i < 50) do begin insert into d values (:i, 'n' || :i); i = i + 1; end
end^
set term ;^
commit;
alter table t1 add constraint t1_pk primary key (id);
alter table t2 add constraint t2_pk primary key (id);
alter table t3 add constraint t3_pk primary key (id);
alter table d add constraint d_pk primary key (id);
create index t2_t1 on t2 (t1_id);
create index t3_t2 on t3 (t2_id);
create index t1_a on t1 (a);
commit;

set heading off;
select 'A1', count(*) from t1 where not exists (select 1 from t2 where t2.t1_id = t1.id and t1.a = 3);
select 'A2', count(*) from t1 where not exists (select 1 from t2 where t2.v = t1.a and t2.v = t1.b);
select 'A3', count(*) from t1 join t2 on t2.t1_id = t1.id where not exists (select 1 from t3 where t3.t2_id = t2.id and t1.a = 3);
select 'A4', count(*) from t1 where exists (select 1 from t2 where t2.t1_id = t1.id and t1.a = 3);
select 'A5', count(*) from t1 join t2 on t2.t1_id = t1.id where exists (select 1 from t3 where t3.t2_id = t2.id and t1.a = 3);

commit;

create database 'tstrv10te' user SYSDBA default character set utf8;
create table t1 (id int not null, a int, b int, n int);
create table t2 (id int not null, t1_id int, v int, k int);
create table t3 (id int not null, t2_id int, w int);
create table d (id int not null, nm varchar(10));
commit;
set term ^;
execute block as declare i int = 1; begin
  while (i <= 2000) do begin
    insert into t1 values (:i, mod(:i, 50), mod(:i, 7), iif(mod(:i, 10) = 0, null, mod(:i, 300)));
    i = i + 1;
  end
  i = 1;
  while (i <= 6000) do begin
    insert into t2 values (:i,
      case when mod(:i, 97) = 0 then null when :i <= 5000 then mod(:i * 7, 1500) + 1 else 2200 + mod(:i, 100) end,
      mod(:i, 13), iif(mod(:i, 11) = 0, null, mod(:i, 40)));
    i = i + 1;
  end
  i = 1;
  while (i <= 4000) do begin
    insert into t3 values (:i, mod(:i * 3, 7000) + 1, mod(:i, 50));
    i = i + 1;
  end
  i = 0;
  while (i < 50) do begin insert into d values (:i, 'n' || :i); i = i + 1; end
end^
set term ;^
commit;
alter table t1 add constraint t1_pk primary key (id);
alter table t2 add constraint t2_pk primary key (id);
alter table t3 add constraint t3_pk primary key (id);
alter table d add constraint d_pk primary key (id);
create index t2_t1 on t2 (t1_id);
create index t3_t2 on t3 (t2_id);
create index t1_a on t1 (a);
commit;

set heading off;
select 'A1', count(*) from t1 where not exists (select 1 from t2 where t2.t1_id = t1.id and t1.a = 3);
select 'A2', count(*) from t1 where not exists (select 1 from t2 where t2.v = t1.a and t2.v = t1.b);
select 'A3', count(*) from t1 join t2 on t2.t1_id = t1.id where not exists (select 1 from t3 where t3.t2_id = t2.id and t1.a = 3);
select 'A4', count(*) from t1 where exists (select 1 from t2 where t2.t1_id = t1.id and t1.a = 3);
select 'A5', count(*) from t1 join t2 on t2.t1_id = t1.id where exists (select 1 from t3 where t3.t2_id = t2.id and t1.a = 3);

select 'N1', count(*) from t1 where 1 = 1 and exists (select 1 from t2 x1 join t2 y1 on y1.id = x1.id where x1.t1_id = t1.id and exists (select 1 from t2 x2 join t2 y2 on y2.id = x2.id where x2.t1_id = x1.v and exists (select 1 from t2 x3 join t2 y3 on y3.id = x3.id where x3.t1_id = x2.v and exists (select 1 from t2 x4 join t2 y4 on y4.id = x4.id where x4.t1_id = x3.v and exists (select 1 from t2 x5 join t2 y5 on y5.id = x5.id where x5.t1_id = x4.v and exists (select 1 from t2 x6 join t2 y6 on y6.id = x6.id where x6.t1_id = x5.v and exists (select 1 from t2 x7 join t2 y7 on y7.id = x7.id where x7.t1_id = x6.v)))))));
set term ^;
execute block returns (tag varchar(5), n bigint) as declare v int = 2; begin
  select count(*) from t1, (select t1_id, count(*) c from t2 group by t1_id) g
  where g.t1_id = t1.id and g.c > :v into :n;
  tag = 'P1'; suspend;
  execute statement ('select count(*) from t1, (select t1_id, count(*) c from t2 group by t1_id) g ' ||
    'where g.t1_id = t1.id and g.c > ?') (:v) into :n;
  tag = 'P2'; suspend;
end^
set term ;^
select 'P3', count(*) from t1, (select t1_id, count(*) c from t2 group by t1_id) g where g.t1_id = t1.id and g.c > 2;

commit;
