-- Test 113: aggregates over p LEFT JOIN c LEFT JOIN v (the note 4.112). The joins multiply the rows: a post
-- with 5 comments and 4 votes gives 20 rows. When nothing but the aggregates reads the null-supplying side
-- of a left join, the join passes one row per post with the number of the matches, and the aggregates over
-- that side read its matches again: 5 + 4 passes instead of 20 rows.
-- Found on the SQLStorm queries 10412, 11978 and 12827.
--
-- The same tables are made in two databases:
--   "tstrv14"  - the default settings;
--   "tstrv14s" - AggregateHashMemory = 512K: the hash aggregation spills its groups to the temp space.
-- Every case checks itself: the query is compared with the same query that has "rand() >= 0" in WHERE. The
-- condition is always true and not deterministic, so the rule is off for that query. A difference raises
-- the exception E_DIFF and the test fails. The explained plan of every case is printed for the reader:
-- "matches replayed" where the aggregates read the matches again, "counted streams" or "Count" where the
-- side is counted only.
--
-- The rule works:
--   T1  - COUNT, SUM, MIN, MAX, AVG over two multiplying sides, hash joins;
--   T2  - DISTINCT aggregates with GROUP BY: the groups are sorted, the rule is off (the weights need the
--         hash aggregation), the result must be the same;
--   T3  - no GROUP BY;
--   T4  - the shape of the SQLStorm query 10412: five left joins, ORDER BY and FETCH FIRST;
--   T5  - the shape of the SQLStorm query 12827: few groups, CASE inside the aggregates;
--   T6  - a second condition in ON (the SQLStorm query 11978);
--   T7  - no aggregate reads the sides: they are counted only;
--   T8  - a few posts read in the order of the primary key: the groups are sorted, the rule is off;
--   T9  - an inner join before the left joins;
--   T10 - HAVING over the aggregates of the two sides;
--   T11 - GROUP BY a column that is not a key: many posts per group;
--   T12 - a side with no rows at all and a side where every post has matches.
--   T18 - no GROUP BY, an inner join before the left joins, DISTINCT over a side;
--   T19 - one left join, no aggregate reads its side: the side is counted only.
-- The rule must not work for the side "c" (it is joined row by row), the sides "v" and "h" are still counted:
--   T13 - an aggregate reads the side and the post together: SUM(c.val + p.score);
--   T14 - the ON of the second join reads the first side;
--   T15 - WHERE reads the side (c.id IS NULL);
--   T16 - the grouping key reads the side.
-- The rule is off, the side is joined row by row: one counted side with the replay folds nothing (every match
-- is still read, one by one), the replay pays from two sides:
--   T17 - one left join, no GROUP BY;
--   T20 - one left join with GROUP BY;
--   T21 - two left joins, WHERE reads the first side: one side is left for the rule.
set bail on;

create database 'tstrv14' user SYSDBA default character set utf8;
create exception e_diff 'the result differs';
create table u (id int not null, name varchar(40), rep int);
create table p (id int not null, owner int, score int, kind int, grp int);
create table c (id int not null, pid int, flag int, val int);
create table v (id int not null, pid int, kind int, amount double precision);
create table b (id int not null, uid int);
create table h (id int not null, pid int, dt timestamp);
create table e (id int not null, pid int);
commit;
set term ^;
execute block as declare i int = 1; declare j int; declare n int = 0; begin
  while (i <= 900) do begin
    insert into u values (:i, 'user ' || mod(:i, 300), mod(:i * 7, 17));
    j = 0;
    while (j < mod(:i, 4)) do begin
      n = n + 1;
      insert into b values (:n, :i);
      j = j + 1;
    end
    i = i + 1;
  end
  i = 1;
  n = 0;
  while (i <= 20000) do begin
    -- every 9th post has no owner, every 11th owner is not a user
    insert into p values (:i, iif(mod(:i, 9) = 0, null, iif(mod(:i, 11) = 0, 5000 + :i, mod(:i * 13, 900) + 1)),
      mod(:i * 31, 1000), mod(:i, 5) + 1, mod(:i, 37));
    -- comments: 0..5 per post, NULLs in val and flag
    j = 0;
    while (j < mod(:i * 7, 6)) do begin
      n = n + 1;
      insert into c values (:n, :i, iif(mod(:n, 5) = 0, null, mod(:n, 3)), iif(mod(:n, 7) = 0, null, mod(:n * 17, 100)));
      j = j + 1;
    end
    -- votes: 0..4 per post
    j = 0;
    while (j < mod(:i * 3, 5)) do begin
      n = n + 1;
      insert into v values (:n, :i, mod(:n, 9) + 1, iif(mod(:n, 6) = 0, null, mod(:n * 29, 500) / 4.0));
      j = j + 1;
    end
    -- history: 1..3 rows for every post
    j = 0;
    while (j <= mod(:i, 3)) do begin
      n = n + 1;
      insert into h values (:n, :i, dateadd(mod(:n * 37, 100000) minute to timestamp '2024-01-01 00:00:00'));
      j = j + 1;
    end
    i = i + 1;
  end
end^
set term ;^
commit;
alter table u add constraint pk_u primary key (id);
alter table p add constraint pk_p primary key (id);
alter table c add constraint pk_c primary key (id);
alter table v add constraint pk_v primary key (id);
alter table b add constraint pk_b primary key (id);
alter table h add constraint pk_h primary key (id);
alter table e add constraint pk_e primary key (id);
create index c_pid on c (pid);
create index v_pid on v (pid);
create index b_uid on b (uid);
create index h_pid on h (pid);
create index e_pid on e (pid);
commit;
-- T1
set explain on;
set planonly on;
select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, max(c.id) a4, count(v.id) a5, sum(v.amount) a6, min(v.amount) a7, avg(v.amount) a8, sum(p.score) a9
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    group by p.id;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision; declare a5 double precision; declare a6 double precision; declare a7 double precision; declare a8 double precision; declare a9 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision; declare b5 double precision; declare b6 double precision; declare b7 double precision; declare b8 double precision; declare b9 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a7, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a8, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a9, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, max(c.id) a4, count(v.id) a5, sum(v.amount) a6, min(v.amount) a7, avg(v.amount) a8, sum(p.score) a9
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    group by p.id) x
  into :a0, :a1, :a2, :a3, :a4, :a5, :a6, :a7, :a8, :a9;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a7, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a8, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a9, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, max(c.id) a4, count(v.id) a5, sum(v.amount) a6, min(v.amount) a7, avg(v.amount) a8, sum(p.score) a9
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    where rand() >= 0
    group by p.id) x
  into :b0, :b1, :b2, :b3, :b4, :b5, :b6, :b7, :b8, :b9;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1) or abs(a5 - b5) > 1e-9 * maxvalue(abs(a5), 1) or abs(a6 - b6) > 1e-9 * maxvalue(abs(a6), 1) or abs(a7 - b7) > 1e-9 * maxvalue(abs(a7), 1) or abs(a8 - b8) > 1e-9 * maxvalue(abs(a8), 1) or abs(a9 - b9) > 1e-9 * maxvalue(abs(a9), 1)) then
    exception e_diff 'T1: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T1', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a7, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a8, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a9, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, max(c.id) a4, count(v.id) a5, sum(v.amount) a6, min(v.amount) a7, avg(v.amount) a8, sum(p.score) a9
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    group by p.id) x;
-- T2
set explain on;
set planonly on;
select p.id k, count(distinct c.flag) a1, sum(distinct c.val) a2, count(distinct v.kind) a3, avg(distinct v.kind) a4, count(c.id) a5, count(*) a6
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    group by p.id;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision; declare a5 double precision; declare a6 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision; declare b5 double precision; declare b6 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0)
  from (select p.id k, count(distinct c.flag) a1, sum(distinct c.val) a2, count(distinct v.kind) a3, avg(distinct v.kind) a4, count(c.id) a5, count(*) a6
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    group by p.id) x
  into :a0, :a1, :a2, :a3, :a4, :a5, :a6;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0)
  from (select p.id k, count(distinct c.flag) a1, sum(distinct c.val) a2, count(distinct v.kind) a3, avg(distinct v.kind) a4, count(c.id) a5, count(*) a6
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    where rand() >= 0
    group by p.id) x
  into :b0, :b1, :b2, :b3, :b4, :b5, :b6;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1) or abs(a5 - b5) > 1e-9 * maxvalue(abs(a5), 1) or abs(a6 - b6) > 1e-9 * maxvalue(abs(a6), 1)) then
    exception e_diff 'T2: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T2', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0)
  from (select p.id k, count(distinct c.flag) a1, sum(distinct c.val) a2, count(distinct v.kind) a3, avg(distinct v.kind) a4, count(c.id) a5, count(*) a6
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    group by p.id) x;
-- T3
set explain on;
set planonly on;
select count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5, max(v.amount) a6, count(distinct c.flag) a7
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    where p.score >= 100;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision; declare a5 double precision; declare a6 double precision; declare a7 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision; declare b5 double precision; declare b6 double precision; declare b7 double precision;
begin
  select count(*), coalesce(sum(1 * coalesce(x.a1, 0)), 0), coalesce(sum(1 * coalesce(x.a2, 0)), 0), coalesce(sum(1 * coalesce(x.a3, 0)), 0), coalesce(sum(1 * coalesce(x.a4, 0)), 0), coalesce(sum(1 * coalesce(x.a5, 0)), 0), coalesce(sum(1 * coalesce(x.a6, 0)), 0), coalesce(sum(1 * coalesce(x.a7, 0)), 0)
  from (select count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5, max(v.amount) a6, count(distinct c.flag) a7
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    where p.score >= 100) x
  into :a0, :a1, :a2, :a3, :a4, :a5, :a6, :a7;
  select count(*), coalesce(sum(1 * coalesce(x.a1, 0)), 0), coalesce(sum(1 * coalesce(x.a2, 0)), 0), coalesce(sum(1 * coalesce(x.a3, 0)), 0), coalesce(sum(1 * coalesce(x.a4, 0)), 0), coalesce(sum(1 * coalesce(x.a5, 0)), 0), coalesce(sum(1 * coalesce(x.a6, 0)), 0), coalesce(sum(1 * coalesce(x.a7, 0)), 0)
  from (select count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5, max(v.amount) a6, count(distinct c.flag) a7
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    where p.score >= 100 and rand() >= 0) x
  into :b0, :b1, :b2, :b3, :b4, :b5, :b6, :b7;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1) or abs(a5 - b5) > 1e-9 * maxvalue(abs(a5), 1) or abs(a6 - b6) > 1e-9 * maxvalue(abs(a6), 1) or abs(a7 - b7) > 1e-9 * maxvalue(abs(a7), 1)) then
    exception e_diff 'T3: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T3', count(*), coalesce(sum(1 * coalesce(x.a1, 0)), 0), coalesce(sum(1 * coalesce(x.a2, 0)), 0), coalesce(sum(1 * coalesce(x.a3, 0)), 0), coalesce(sum(1 * coalesce(x.a4, 0)), 0), coalesce(sum(1 * coalesce(x.a5, 0)), 0), coalesce(sum(1 * coalesce(x.a6, 0)), 0), coalesce(sum(1 * coalesce(x.a7, 0)), 0)
  from (select count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5, max(v.amount) a6, count(distinct c.flag) a7
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    where p.score >= 100) x;
-- T4
set explain on;
set planonly on;
select p.id || '|' || coalesce(u.name, '~') k, count(c.id) a1, count(v.id) a2, count(b.id) a3, max(datediff(minute from timestamp '2024-01-01 00:00:00' to h.dt)) a4, max(p.score) a5
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid left join b on u.id = b.uid left join h on p.id = h.pid
    where p.score >= 300
    group by p.id, p.score, u.name;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision; declare a5 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision; declare b5 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.id || '|' || coalesce(u.name, '~') k, count(c.id) a1, count(v.id) a2, count(b.id) a3, max(datediff(minute from timestamp '2024-01-01 00:00:00' to h.dt)) a4, max(p.score) a5
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid left join b on u.id = b.uid left join h on p.id = h.pid
    where p.score >= 300
    group by p.id, p.score, u.name) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.id || '|' || coalesce(u.name, '~') k, count(c.id) a1, count(v.id) a2, count(b.id) a3, max(datediff(minute from timestamp '2024-01-01 00:00:00' to h.dt)) a4, max(p.score) a5
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid left join b on u.id = b.uid left join h on p.id = h.pid
    where p.score >= 300 and rand() >= 0
    group by p.id, p.score, u.name) x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1) or abs(a5 - b5) > 1e-9 * maxvalue(abs(a5), 1)) then
    exception e_diff 'T4: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T4', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.id || '|' || coalesce(u.name, '~') k, count(c.id) a1, count(v.id) a2, count(b.id) a3, max(datediff(minute from timestamp '2024-01-01 00:00:00' to h.dt)) a4, max(p.score) a5
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid left join b on u.id = b.uid left join h on p.id = h.pid
    where p.score >= 300
    group by p.id, p.score, u.name) x;
-- T5
set explain on;
set planonly on;
select p.kind k, count(case when p.kind = 1 then 1 end) a1, count(case when p.kind = 2 then 1 end) a2, sum(case when v.kind = 2 then 1 else 0 end) a3, sum(case when v.kind = 3 then 1 else 0 end) a4, avg(cast(u.rep as double precision)) a5
    from p left join v on p.id = v.pid left join u on p.owner = u.id
    where p.score >= 200
    group by p.kind;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision; declare a5 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision; declare b5 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.kind k, count(case when p.kind = 1 then 1 end) a1, count(case when p.kind = 2 then 1 end) a2, sum(case when v.kind = 2 then 1 else 0 end) a3, sum(case when v.kind = 3 then 1 else 0 end) a4, avg(cast(u.rep as double precision)) a5
    from p left join v on p.id = v.pid left join u on p.owner = u.id
    where p.score >= 200
    group by p.kind) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.kind k, count(case when p.kind = 1 then 1 end) a1, count(case when p.kind = 2 then 1 end) a2, sum(case when v.kind = 2 then 1 else 0 end) a3, sum(case when v.kind = 3 then 1 else 0 end) a4, avg(cast(u.rep as double precision)) a5
    from p left join v on p.id = v.pid left join u on p.owner = u.id
    where p.score >= 200 and rand() >= 0
    group by p.kind) x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1) or abs(a5 - b5) > 1e-9 * maxvalue(abs(a5), 1)) then
    exception e_diff 'T5: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T5', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.kind k, count(case when p.kind = 1 then 1 end) a1, count(case when p.kind = 2 then 1 end) a2, sum(case when v.kind = 2 then 1 else 0 end) a3, sum(case when v.kind = 3 then 1 else 0 end) a4, avg(cast(u.rep as double precision)) a5
    from p left join v on p.id = v.pid left join u on p.owner = u.id
    where p.score >= 200
    group by p.kind) x;
-- T6
set explain on;
set planonly on;
select p.id || '|' || coalesce(u.name, '~') k, count(c.id) a1, avg(v.amount) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid and v.kind = 8
    where p.score >= 500
    group by p.id, p.score, u.name;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id || '|' || coalesce(u.name, '~') k, count(c.id) a1, avg(v.amount) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid and v.kind = 8
    where p.score >= 500
    group by p.id, p.score, u.name) x
  into :a0, :a1, :a2, :a3;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id || '|' || coalesce(u.name, '~') k, count(c.id) a1, avg(v.amount) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid and v.kind = 8
    where p.score >= 500 and rand() >= 0
    group by p.id, p.score, u.name) x
  into :b0, :b1, :b2, :b3;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1)) then
    exception e_diff 'T6: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T6', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id || '|' || coalesce(u.name, '~') k, count(c.id) a1, avg(v.amount) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid and v.kind = 8
    where p.score >= 500
    group by p.id, p.score, u.name) x;
-- T7
set explain on;
set planonly on;
select p.id k, count(*) a1, sum(p.score) a2, max(p.kind) a3
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    group by p.id;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id k, count(*) a1, sum(p.score) a2, max(p.kind) a3
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    group by p.id) x
  into :a0, :a1, :a2, :a3;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id k, count(*) a1, sum(p.score) a2, max(p.kind) a3
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    where rand() >= 0
    group by p.id) x
  into :b0, :b1, :b2, :b3;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1)) then
    exception e_diff 'T7: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T7', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id k, count(*) a1, sum(p.score) a2, max(p.kind) a3
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    group by p.id) x;
-- T8
set explain on;
set planonly on;
select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5, count(distinct c.flag) a6
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    where p.id between 100 and 160
    group by p.id;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision; declare a5 double precision; declare a6 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision; declare b5 double precision; declare b6 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5, count(distinct c.flag) a6
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    where p.id between 100 and 160
    group by p.id) x
  into :a0, :a1, :a2, :a3, :a4, :a5, :a6;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5, count(distinct c.flag) a6
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    where p.id between 100 and 160 and rand() >= 0
    group by p.id) x
  into :b0, :b1, :b2, :b3, :b4, :b5, :b6;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1) or abs(a5 - b5) > 1e-9 * maxvalue(abs(a5), 1) or abs(a6 - b6) > 1e-9 * maxvalue(abs(a6), 1)) then
    exception e_diff 'T8: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T8', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5, count(distinct c.flag) a6
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    where p.id between 100 and 160
    group by p.id) x;
-- T9
set explain on;
set planonly on;
select p.id || '|' || u.name k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5
    from p join u on u.id = p.owner left join c on c.pid = p.id left join v on v.pid = p.id
    group by p.id, u.name;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision; declare a5 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision; declare b5 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.id || '|' || u.name k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5
    from p join u on u.id = p.owner left join c on c.pid = p.id left join v on v.pid = p.id
    group by p.id, u.name) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.id || '|' || u.name k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5
    from p join u on u.id = p.owner left join c on c.pid = p.id left join v on v.pid = p.id
    where rand() >= 0
    group by p.id, u.name) x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1) or abs(a5 - b5) > 1e-9 * maxvalue(abs(a5), 1)) then
    exception e_diff 'T9: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T9', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.id || '|' || u.name k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5
    from p join u on u.id = p.owner left join c on c.pid = p.id left join v on v.pid = p.id
    group by p.id, u.name) x;
-- T10
set explain on;
set planonly on;
select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    group by p.id
    having count(c.id) > 2 and sum(v.amount) > 100;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision; declare a5 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision; declare b5 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    group by p.id
    having count(c.id) > 2 and sum(v.amount) > 100) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    where rand() >= 0
    group by p.id
    having count(c.id) > 2 and sum(v.amount) > 100) x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1) or abs(a5 - b5) > 1e-9 * maxvalue(abs(a5), 1)) then
    exception e_diff 'T10: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T10', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    group by p.id
    having count(c.id) > 2 and sum(v.amount) > 100) x;
-- T11
set explain on;
set planonly on;
select p.grp k, count(*) a1, count(c.id) a2, sum(c.val) a3, min(c.val) a4, count(v.id) a5, sum(v.amount) a6, count(distinct v.kind) a7
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    group by p.grp;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision; declare a5 double precision; declare a6 double precision; declare a7 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision; declare b5 double precision; declare b6 double precision; declare b7 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a7, 0)), 0)
  from (select p.grp k, count(*) a1, count(c.id) a2, sum(c.val) a3, min(c.val) a4, count(v.id) a5, sum(v.amount) a6, count(distinct v.kind) a7
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    group by p.grp) x
  into :a0, :a1, :a2, :a3, :a4, :a5, :a6, :a7;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a7, 0)), 0)
  from (select p.grp k, count(*) a1, count(c.id) a2, sum(c.val) a3, min(c.val) a4, count(v.id) a5, sum(v.amount) a6, count(distinct v.kind) a7
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    where rand() >= 0
    group by p.grp) x
  into :b0, :b1, :b2, :b3, :b4, :b5, :b6, :b7;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1) or abs(a5 - b5) > 1e-9 * maxvalue(abs(a5), 1) or abs(a6 - b6) > 1e-9 * maxvalue(abs(a6), 1) or abs(a7 - b7) > 1e-9 * maxvalue(abs(a7), 1)) then
    exception e_diff 'T11: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T11', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a7, 0)), 0)
  from (select p.grp k, count(*) a1, count(c.id) a2, sum(c.val) a3, min(c.val) a4, count(v.id) a5, sum(v.amount) a6, count(distinct v.kind) a7
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    group by p.grp) x;
-- T12
set explain on;
set planonly on;
select p.id k, count(*) a1, count(e.id) a2, max(e.id) a3, count(h.id) a4, min(h.id) a5, count(distinct h.id) a6
    from p left join e on e.pid = p.id left join h on h.pid = p.id
    group by p.id;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision; declare a5 double precision; declare a6 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision; declare b5 double precision; declare b6 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0)
  from (select p.id k, count(*) a1, count(e.id) a2, max(e.id) a3, count(h.id) a4, min(h.id) a5, count(distinct h.id) a6
    from p left join e on e.pid = p.id left join h on h.pid = p.id
    group by p.id) x
  into :a0, :a1, :a2, :a3, :a4, :a5, :a6;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0)
  from (select p.id k, count(*) a1, count(e.id) a2, max(e.id) a3, count(h.id) a4, min(h.id) a5, count(distinct h.id) a6
    from p left join e on e.pid = p.id left join h on h.pid = p.id
    where rand() >= 0
    group by p.id) x
  into :b0, :b1, :b2, :b3, :b4, :b5, :b6;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1) or abs(a5 - b5) > 1e-9 * maxvalue(abs(a5), 1) or abs(a6 - b6) > 1e-9 * maxvalue(abs(a6), 1)) then
    exception e_diff 'T12: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T12', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0)
  from (select p.id k, count(*) a1, count(e.id) a2, max(e.id) a3, count(h.id) a4, min(h.id) a5, count(distinct h.id) a6
    from p left join e on e.pid = p.id left join h on h.pid = p.id
    group by p.id) x;
-- T17
set explain on;
set planonly on;
select count(*) a1, count(c.id) a2, sum(c.val) a3, count(distinct c.flag) a4, max(c.id) a5
    from p left join c on c.pid = p.id
    where p.score < 20;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision; declare a5 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision; declare b5 double precision;
begin
  select count(*), coalesce(sum(1 * coalesce(x.a1, 0)), 0), coalesce(sum(1 * coalesce(x.a2, 0)), 0), coalesce(sum(1 * coalesce(x.a3, 0)), 0), coalesce(sum(1 * coalesce(x.a4, 0)), 0), coalesce(sum(1 * coalesce(x.a5, 0)), 0)
  from (select count(*) a1, count(c.id) a2, sum(c.val) a3, count(distinct c.flag) a4, max(c.id) a5
    from p left join c on c.pid = p.id
    where p.score < 20) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), coalesce(sum(1 * coalesce(x.a1, 0)), 0), coalesce(sum(1 * coalesce(x.a2, 0)), 0), coalesce(sum(1 * coalesce(x.a3, 0)), 0), coalesce(sum(1 * coalesce(x.a4, 0)), 0), coalesce(sum(1 * coalesce(x.a5, 0)), 0)
  from (select count(*) a1, count(c.id) a2, sum(c.val) a3, count(distinct c.flag) a4, max(c.id) a5
    from p left join c on c.pid = p.id
    where p.score < 20 and rand() >= 0) x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1) or abs(a5 - b5) > 1e-9 * maxvalue(abs(a5), 1)) then
    exception e_diff 'T17: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T17', count(*), coalesce(sum(1 * coalesce(x.a1, 0)), 0), coalesce(sum(1 * coalesce(x.a2, 0)), 0), coalesce(sum(1 * coalesce(x.a3, 0)), 0), coalesce(sum(1 * coalesce(x.a4, 0)), 0), coalesce(sum(1 * coalesce(x.a5, 0)), 0)
  from (select count(*) a1, count(c.id) a2, sum(c.val) a3, count(distinct c.flag) a4, max(c.id) a5
    from p left join c on c.pid = p.id
    where p.score < 20) x;
-- T18
set explain on;
set planonly on;
select count(*) a1, count(c.id) a2, sum(c.val) a3, max(v.id) a4, count(v.id) a5, sum(distinct v.kind) a6
    from p join u on u.id = p.owner left join c on c.pid = p.id left join v on v.pid = p.id
    where u.id < 20;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision; declare a5 double precision; declare a6 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision; declare b5 double precision; declare b6 double precision;
begin
  select count(*), coalesce(sum(1 * coalesce(x.a1, 0)), 0), coalesce(sum(1 * coalesce(x.a2, 0)), 0), coalesce(sum(1 * coalesce(x.a3, 0)), 0), coalesce(sum(1 * coalesce(x.a4, 0)), 0), coalesce(sum(1 * coalesce(x.a5, 0)), 0), coalesce(sum(1 * coalesce(x.a6, 0)), 0)
  from (select count(*) a1, count(c.id) a2, sum(c.val) a3, max(v.id) a4, count(v.id) a5, sum(distinct v.kind) a6
    from p join u on u.id = p.owner left join c on c.pid = p.id left join v on v.pid = p.id
    where u.id < 20) x
  into :a0, :a1, :a2, :a3, :a4, :a5, :a6;
  select count(*), coalesce(sum(1 * coalesce(x.a1, 0)), 0), coalesce(sum(1 * coalesce(x.a2, 0)), 0), coalesce(sum(1 * coalesce(x.a3, 0)), 0), coalesce(sum(1 * coalesce(x.a4, 0)), 0), coalesce(sum(1 * coalesce(x.a5, 0)), 0), coalesce(sum(1 * coalesce(x.a6, 0)), 0)
  from (select count(*) a1, count(c.id) a2, sum(c.val) a3, max(v.id) a4, count(v.id) a5, sum(distinct v.kind) a6
    from p join u on u.id = p.owner left join c on c.pid = p.id left join v on v.pid = p.id
    where u.id < 20 and rand() >= 0) x
  into :b0, :b1, :b2, :b3, :b4, :b5, :b6;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1) or abs(a5 - b5) > 1e-9 * maxvalue(abs(a5), 1) or abs(a6 - b6) > 1e-9 * maxvalue(abs(a6), 1)) then
    exception e_diff 'T18: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T18', count(*), coalesce(sum(1 * coalesce(x.a1, 0)), 0), coalesce(sum(1 * coalesce(x.a2, 0)), 0), coalesce(sum(1 * coalesce(x.a3, 0)), 0), coalesce(sum(1 * coalesce(x.a4, 0)), 0), coalesce(sum(1 * coalesce(x.a5, 0)), 0), coalesce(sum(1 * coalesce(x.a6, 0)), 0)
  from (select count(*) a1, count(c.id) a2, sum(c.val) a3, max(v.id) a4, count(v.id) a5, sum(distinct v.kind) a6
    from p join u on u.id = p.owner left join c on c.pid = p.id left join v on v.pid = p.id
    where u.id < 20) x;
-- T13
set explain on;
set planonly on;
select p.id k, count(*) a1, sum(c.val + p.score) a2, count(v.id) a3, sum(v.amount) a4, count(h.id) a5, max(h.id) a6
    from p left join c on c.pid = p.id left join v on v.pid = p.id left join h on h.pid = p.id
    group by p.id;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision; declare a5 double precision; declare a6 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision; declare b5 double precision; declare b6 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0)
  from (select p.id k, count(*) a1, sum(c.val + p.score) a2, count(v.id) a3, sum(v.amount) a4, count(h.id) a5, max(h.id) a6
    from p left join c on c.pid = p.id left join v on v.pid = p.id left join h on h.pid = p.id
    group by p.id) x
  into :a0, :a1, :a2, :a3, :a4, :a5, :a6;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0)
  from (select p.id k, count(*) a1, sum(c.val + p.score) a2, count(v.id) a3, sum(v.amount) a4, count(h.id) a5, max(h.id) a6
    from p left join c on c.pid = p.id left join v on v.pid = p.id left join h on h.pid = p.id
    where rand() >= 0
    group by p.id) x
  into :b0, :b1, :b2, :b3, :b4, :b5, :b6;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1) or abs(a5 - b5) > 1e-9 * maxvalue(abs(a5), 1) or abs(a6 - b6) > 1e-9 * maxvalue(abs(a6), 1)) then
    exception e_diff 'T13: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T13', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0)
  from (select p.id k, count(*) a1, sum(c.val + p.score) a2, count(v.id) a3, sum(v.amount) a4, count(h.id) a5, max(h.id) a6
    from p left join c on c.pid = p.id left join v on v.pid = p.id left join h on h.pid = p.id
    group by p.id) x;
-- T14
set explain on;
set planonly on;
select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5, count(h.id) a6, max(h.id) a7
    from p left join c on c.pid = p.id left join v on v.pid = c.id + 3 left join h on h.pid = p.id
    group by p.id;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision; declare a5 double precision; declare a6 double precision; declare a7 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision; declare b5 double precision; declare b6 double precision; declare b7 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a7, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5, count(h.id) a6, max(h.id) a7
    from p left join c on c.pid = p.id left join v on v.pid = c.id + 3 left join h on h.pid = p.id
    group by p.id) x
  into :a0, :a1, :a2, :a3, :a4, :a5, :a6, :a7;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a7, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5, count(h.id) a6, max(h.id) a7
    from p left join c on c.pid = p.id left join v on v.pid = c.id + 3 left join h on h.pid = p.id
    where rand() >= 0
    group by p.id) x
  into :b0, :b1, :b2, :b3, :b4, :b5, :b6, :b7;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1) or abs(a5 - b5) > 1e-9 * maxvalue(abs(a5), 1) or abs(a6 - b6) > 1e-9 * maxvalue(abs(a6), 1) or abs(a7 - b7) > 1e-9 * maxvalue(abs(a7), 1)) then
    exception e_diff 'T14: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T14', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a7, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5, count(h.id) a6, max(h.id) a7
    from p left join c on c.pid = p.id left join v on v.pid = c.id + 3 left join h on h.pid = p.id
    group by p.id) x;
-- T15
set explain on;
set planonly on;
select p.id k, count(*) a1, count(c.id) a2, count(v.id) a3, sum(v.amount) a4, count(h.id) a5, max(h.id) a6
    from p left join c on c.pid = p.id left join v on v.pid = p.id left join h on h.pid = p.id
    where c.id is null
    group by p.id;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision; declare a5 double precision; declare a6 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision; declare b5 double precision; declare b6 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, count(v.id) a3, sum(v.amount) a4, count(h.id) a5, max(h.id) a6
    from p left join c on c.pid = p.id left join v on v.pid = p.id left join h on h.pid = p.id
    where c.id is null
    group by p.id) x
  into :a0, :a1, :a2, :a3, :a4, :a5, :a6;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, count(v.id) a3, sum(v.amount) a4, count(h.id) a5, max(h.id) a6
    from p left join c on c.pid = p.id left join v on v.pid = p.id left join h on h.pid = p.id
    where c.id is null and rand() >= 0
    group by p.id) x
  into :b0, :b1, :b2, :b3, :b4, :b5, :b6;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1) or abs(a5 - b5) > 1e-9 * maxvalue(abs(a5), 1) or abs(a6 - b6) > 1e-9 * maxvalue(abs(a6), 1)) then
    exception e_diff 'T15: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T15', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, count(v.id) a3, sum(v.amount) a4, count(h.id) a5, max(h.id) a6
    from p left join c on c.pid = p.id left join v on v.pid = p.id left join h on h.pid = p.id
    where c.id is null
    group by p.id) x;
-- T16
set explain on;
set planonly on;
select p.id || '|' || coalesce(c.flag, -1) k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5, count(h.id) a6, max(h.id) a7
    from p left join c on c.pid = p.id left join v on v.pid = p.id left join h on h.pid = p.id
    group by p.id, c.flag;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision; declare a5 double precision; declare a6 double precision; declare a7 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision; declare b5 double precision; declare b6 double precision; declare b7 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a7, 0)), 0)
  from (select p.id || '|' || coalesce(c.flag, -1) k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5, count(h.id) a6, max(h.id) a7
    from p left join c on c.pid = p.id left join v on v.pid = p.id left join h on h.pid = p.id
    group by p.id, c.flag) x
  into :a0, :a1, :a2, :a3, :a4, :a5, :a6, :a7;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a7, 0)), 0)
  from (select p.id || '|' || coalesce(c.flag, -1) k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5, count(h.id) a6, max(h.id) a7
    from p left join c on c.pid = p.id left join v on v.pid = p.id left join h on h.pid = p.id
    where rand() >= 0
    group by p.id, c.flag) x
  into :b0, :b1, :b2, :b3, :b4, :b5, :b6, :b7;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1) or abs(a5 - b5) > 1e-9 * maxvalue(abs(a5), 1) or abs(a6 - b6) > 1e-9 * maxvalue(abs(a6), 1) or abs(a7 - b7) > 1e-9 * maxvalue(abs(a7), 1)) then
    exception e_diff 'T16: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T16', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a7, 0)), 0)
  from (select p.id || '|' || coalesce(c.flag, -1) k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5, count(h.id) a6, max(h.id) a7
    from p left join c on c.pid = p.id left join v on v.pid = p.id left join h on h.pid = p.id
    group by p.id, c.flag) x;
-- T19
set explain on;
set planonly on;
select p.id k, count(*) a1, sum(p.score) a2, max(p.kind) a3
    from p left join c on c.pid = p.id
    group by p.id;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id k, count(*) a1, sum(p.score) a2, max(p.kind) a3
    from p left join c on c.pid = p.id
    group by p.id) x
  into :a0, :a1, :a2, :a3;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id k, count(*) a1, sum(p.score) a2, max(p.kind) a3
    from p left join c on c.pid = p.id
    where rand() >= 0
    group by p.id) x
  into :b0, :b1, :b2, :b3;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1)) then
    exception e_diff 'T19: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T19', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id k, count(*) a1, sum(p.score) a2, max(p.kind) a3
    from p left join c on c.pid = p.id
    group by p.id) x;
-- T20
set explain on;
set planonly on;
select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, max(c.id) a4, sum(p.score) a5
    from p left join c on c.pid = p.id
    group by p.id;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision; declare a5 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision; declare b5 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, max(c.id) a4, sum(p.score) a5
    from p left join c on c.pid = p.id
    group by p.id) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, max(c.id) a4, sum(p.score) a5
    from p left join c on c.pid = p.id
    where rand() >= 0
    group by p.id) x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1) or abs(a5 - b5) > 1e-9 * maxvalue(abs(a5), 1)) then
    exception e_diff 'T20: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T20', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, max(c.id) a4, sum(p.score) a5
    from p left join c on c.pid = p.id
    group by p.id) x;
-- T21
set explain on;
set planonly on;
select p.id k, count(*) a1, count(c.id) a2, count(v.id) a3, sum(v.amount) a4
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    where c.id is null
    group by p.id;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, count(v.id) a3, sum(v.amount) a4
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    where c.id is null
    group by p.id) x
  into :a0, :a1, :a2, :a3, :a4;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, count(v.id) a3, sum(v.amount) a4
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    where c.id is null and rand() >= 0
    group by p.id) x
  into :b0, :b1, :b2, :b3, :b4;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1)) then
    exception e_diff 'T21: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T21', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, count(v.id) a3, sum(v.amount) a4
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    where c.id is null
    group by p.id) x;
commit;
drop database;

create database 'tstrv14s' user SYSDBA default character set utf8;
create exception e_diff 'the result differs';
create table u (id int not null, name varchar(40), rep int);
create table p (id int not null, owner int, score int, kind int, grp int);
create table c (id int not null, pid int, flag int, val int);
create table v (id int not null, pid int, kind int, amount double precision);
create table b (id int not null, uid int);
create table h (id int not null, pid int, dt timestamp);
create table e (id int not null, pid int);
commit;
set term ^;
execute block as declare i int = 1; declare j int; declare n int = 0; begin
  while (i <= 900) do begin
    insert into u values (:i, 'user ' || mod(:i, 300), mod(:i * 7, 17));
    j = 0;
    while (j < mod(:i, 4)) do begin
      n = n + 1;
      insert into b values (:n, :i);
      j = j + 1;
    end
    i = i + 1;
  end
  i = 1;
  n = 0;
  while (i <= 20000) do begin
    -- every 9th post has no owner, every 11th owner is not a user
    insert into p values (:i, iif(mod(:i, 9) = 0, null, iif(mod(:i, 11) = 0, 5000 + :i, mod(:i * 13, 900) + 1)),
      mod(:i * 31, 1000), mod(:i, 5) + 1, mod(:i, 37));
    -- comments: 0..5 per post, NULLs in val and flag
    j = 0;
    while (j < mod(:i * 7, 6)) do begin
      n = n + 1;
      insert into c values (:n, :i, iif(mod(:n, 5) = 0, null, mod(:n, 3)), iif(mod(:n, 7) = 0, null, mod(:n * 17, 100)));
      j = j + 1;
    end
    -- votes: 0..4 per post
    j = 0;
    while (j < mod(:i * 3, 5)) do begin
      n = n + 1;
      insert into v values (:n, :i, mod(:n, 9) + 1, iif(mod(:n, 6) = 0, null, mod(:n * 29, 500) / 4.0));
      j = j + 1;
    end
    -- history: 1..3 rows for every post
    j = 0;
    while (j <= mod(:i, 3)) do begin
      n = n + 1;
      insert into h values (:n, :i, dateadd(mod(:n * 37, 100000) minute to timestamp '2024-01-01 00:00:00'));
      j = j + 1;
    end
    i = i + 1;
  end
end^
set term ;^
commit;
alter table u add constraint pk_u primary key (id);
alter table p add constraint pk_p primary key (id);
alter table c add constraint pk_c primary key (id);
alter table v add constraint pk_v primary key (id);
alter table b add constraint pk_b primary key (id);
alter table h add constraint pk_h primary key (id);
alter table e add constraint pk_e primary key (id);
create index c_pid on c (pid);
create index v_pid on v (pid);
create index b_uid on b (uid);
create index h_pid on h (pid);
create index e_pid on e (pid);
commit;
-- T1
set explain on;
set planonly on;
select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, max(c.id) a4, count(v.id) a5, sum(v.amount) a6, min(v.amount) a7, avg(v.amount) a8, sum(p.score) a9
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    group by p.id;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision; declare a5 double precision; declare a6 double precision; declare a7 double precision; declare a8 double precision; declare a9 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision; declare b5 double precision; declare b6 double precision; declare b7 double precision; declare b8 double precision; declare b9 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a7, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a8, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a9, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, max(c.id) a4, count(v.id) a5, sum(v.amount) a6, min(v.amount) a7, avg(v.amount) a8, sum(p.score) a9
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    group by p.id) x
  into :a0, :a1, :a2, :a3, :a4, :a5, :a6, :a7, :a8, :a9;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a7, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a8, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a9, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, max(c.id) a4, count(v.id) a5, sum(v.amount) a6, min(v.amount) a7, avg(v.amount) a8, sum(p.score) a9
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    where rand() >= 0
    group by p.id) x
  into :b0, :b1, :b2, :b3, :b4, :b5, :b6, :b7, :b8, :b9;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1) or abs(a5 - b5) > 1e-9 * maxvalue(abs(a5), 1) or abs(a6 - b6) > 1e-9 * maxvalue(abs(a6), 1) or abs(a7 - b7) > 1e-9 * maxvalue(abs(a7), 1) or abs(a8 - b8) > 1e-9 * maxvalue(abs(a8), 1) or abs(a9 - b9) > 1e-9 * maxvalue(abs(a9), 1)) then
    exception e_diff 'T1: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T1', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a7, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a8, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a9, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, max(c.id) a4, count(v.id) a5, sum(v.amount) a6, min(v.amount) a7, avg(v.amount) a8, sum(p.score) a9
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    group by p.id) x;
-- T2
set explain on;
set planonly on;
select p.id k, count(distinct c.flag) a1, sum(distinct c.val) a2, count(distinct v.kind) a3, avg(distinct v.kind) a4, count(c.id) a5, count(*) a6
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    group by p.id;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision; declare a5 double precision; declare a6 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision; declare b5 double precision; declare b6 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0)
  from (select p.id k, count(distinct c.flag) a1, sum(distinct c.val) a2, count(distinct v.kind) a3, avg(distinct v.kind) a4, count(c.id) a5, count(*) a6
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    group by p.id) x
  into :a0, :a1, :a2, :a3, :a4, :a5, :a6;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0)
  from (select p.id k, count(distinct c.flag) a1, sum(distinct c.val) a2, count(distinct v.kind) a3, avg(distinct v.kind) a4, count(c.id) a5, count(*) a6
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    where rand() >= 0
    group by p.id) x
  into :b0, :b1, :b2, :b3, :b4, :b5, :b6;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1) or abs(a5 - b5) > 1e-9 * maxvalue(abs(a5), 1) or abs(a6 - b6) > 1e-9 * maxvalue(abs(a6), 1)) then
    exception e_diff 'T2: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T2', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0)
  from (select p.id k, count(distinct c.flag) a1, sum(distinct c.val) a2, count(distinct v.kind) a3, avg(distinct v.kind) a4, count(c.id) a5, count(*) a6
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    group by p.id) x;
-- T3
set explain on;
set planonly on;
select count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5, max(v.amount) a6, count(distinct c.flag) a7
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    where p.score >= 100;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision; declare a5 double precision; declare a6 double precision; declare a7 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision; declare b5 double precision; declare b6 double precision; declare b7 double precision;
begin
  select count(*), coalesce(sum(1 * coalesce(x.a1, 0)), 0), coalesce(sum(1 * coalesce(x.a2, 0)), 0), coalesce(sum(1 * coalesce(x.a3, 0)), 0), coalesce(sum(1 * coalesce(x.a4, 0)), 0), coalesce(sum(1 * coalesce(x.a5, 0)), 0), coalesce(sum(1 * coalesce(x.a6, 0)), 0), coalesce(sum(1 * coalesce(x.a7, 0)), 0)
  from (select count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5, max(v.amount) a6, count(distinct c.flag) a7
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    where p.score >= 100) x
  into :a0, :a1, :a2, :a3, :a4, :a5, :a6, :a7;
  select count(*), coalesce(sum(1 * coalesce(x.a1, 0)), 0), coalesce(sum(1 * coalesce(x.a2, 0)), 0), coalesce(sum(1 * coalesce(x.a3, 0)), 0), coalesce(sum(1 * coalesce(x.a4, 0)), 0), coalesce(sum(1 * coalesce(x.a5, 0)), 0), coalesce(sum(1 * coalesce(x.a6, 0)), 0), coalesce(sum(1 * coalesce(x.a7, 0)), 0)
  from (select count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5, max(v.amount) a6, count(distinct c.flag) a7
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    where p.score >= 100 and rand() >= 0) x
  into :b0, :b1, :b2, :b3, :b4, :b5, :b6, :b7;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1) or abs(a5 - b5) > 1e-9 * maxvalue(abs(a5), 1) or abs(a6 - b6) > 1e-9 * maxvalue(abs(a6), 1) or abs(a7 - b7) > 1e-9 * maxvalue(abs(a7), 1)) then
    exception e_diff 'T3: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T3', count(*), coalesce(sum(1 * coalesce(x.a1, 0)), 0), coalesce(sum(1 * coalesce(x.a2, 0)), 0), coalesce(sum(1 * coalesce(x.a3, 0)), 0), coalesce(sum(1 * coalesce(x.a4, 0)), 0), coalesce(sum(1 * coalesce(x.a5, 0)), 0), coalesce(sum(1 * coalesce(x.a6, 0)), 0), coalesce(sum(1 * coalesce(x.a7, 0)), 0)
  from (select count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5, max(v.amount) a6, count(distinct c.flag) a7
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    where p.score >= 100) x;
-- T4
set explain on;
set planonly on;
select p.id || '|' || coalesce(u.name, '~') k, count(c.id) a1, count(v.id) a2, count(b.id) a3, max(datediff(minute from timestamp '2024-01-01 00:00:00' to h.dt)) a4, max(p.score) a5
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid left join b on u.id = b.uid left join h on p.id = h.pid
    where p.score >= 300
    group by p.id, p.score, u.name;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision; declare a5 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision; declare b5 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.id || '|' || coalesce(u.name, '~') k, count(c.id) a1, count(v.id) a2, count(b.id) a3, max(datediff(minute from timestamp '2024-01-01 00:00:00' to h.dt)) a4, max(p.score) a5
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid left join b on u.id = b.uid left join h on p.id = h.pid
    where p.score >= 300
    group by p.id, p.score, u.name) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.id || '|' || coalesce(u.name, '~') k, count(c.id) a1, count(v.id) a2, count(b.id) a3, max(datediff(minute from timestamp '2024-01-01 00:00:00' to h.dt)) a4, max(p.score) a5
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid left join b on u.id = b.uid left join h on p.id = h.pid
    where p.score >= 300 and rand() >= 0
    group by p.id, p.score, u.name) x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1) or abs(a5 - b5) > 1e-9 * maxvalue(abs(a5), 1)) then
    exception e_diff 'T4: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T4', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.id || '|' || coalesce(u.name, '~') k, count(c.id) a1, count(v.id) a2, count(b.id) a3, max(datediff(minute from timestamp '2024-01-01 00:00:00' to h.dt)) a4, max(p.score) a5
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid left join b on u.id = b.uid left join h on p.id = h.pid
    where p.score >= 300
    group by p.id, p.score, u.name) x;
-- T5
set explain on;
set planonly on;
select p.kind k, count(case when p.kind = 1 then 1 end) a1, count(case when p.kind = 2 then 1 end) a2, sum(case when v.kind = 2 then 1 else 0 end) a3, sum(case when v.kind = 3 then 1 else 0 end) a4, avg(cast(u.rep as double precision)) a5
    from p left join v on p.id = v.pid left join u on p.owner = u.id
    where p.score >= 200
    group by p.kind;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision; declare a5 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision; declare b5 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.kind k, count(case when p.kind = 1 then 1 end) a1, count(case when p.kind = 2 then 1 end) a2, sum(case when v.kind = 2 then 1 else 0 end) a3, sum(case when v.kind = 3 then 1 else 0 end) a4, avg(cast(u.rep as double precision)) a5
    from p left join v on p.id = v.pid left join u on p.owner = u.id
    where p.score >= 200
    group by p.kind) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.kind k, count(case when p.kind = 1 then 1 end) a1, count(case when p.kind = 2 then 1 end) a2, sum(case when v.kind = 2 then 1 else 0 end) a3, sum(case when v.kind = 3 then 1 else 0 end) a4, avg(cast(u.rep as double precision)) a5
    from p left join v on p.id = v.pid left join u on p.owner = u.id
    where p.score >= 200 and rand() >= 0
    group by p.kind) x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1) or abs(a5 - b5) > 1e-9 * maxvalue(abs(a5), 1)) then
    exception e_diff 'T5: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T5', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.kind k, count(case when p.kind = 1 then 1 end) a1, count(case when p.kind = 2 then 1 end) a2, sum(case when v.kind = 2 then 1 else 0 end) a3, sum(case when v.kind = 3 then 1 else 0 end) a4, avg(cast(u.rep as double precision)) a5
    from p left join v on p.id = v.pid left join u on p.owner = u.id
    where p.score >= 200
    group by p.kind) x;
-- T6
set explain on;
set planonly on;
select p.id || '|' || coalesce(u.name, '~') k, count(c.id) a1, avg(v.amount) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid and v.kind = 8
    where p.score >= 500
    group by p.id, p.score, u.name;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id || '|' || coalesce(u.name, '~') k, count(c.id) a1, avg(v.amount) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid and v.kind = 8
    where p.score >= 500
    group by p.id, p.score, u.name) x
  into :a0, :a1, :a2, :a3;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id || '|' || coalesce(u.name, '~') k, count(c.id) a1, avg(v.amount) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid and v.kind = 8
    where p.score >= 500 and rand() >= 0
    group by p.id, p.score, u.name) x
  into :b0, :b1, :b2, :b3;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1)) then
    exception e_diff 'T6: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T6', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id || '|' || coalesce(u.name, '~') k, count(c.id) a1, avg(v.amount) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid and v.kind = 8
    where p.score >= 500
    group by p.id, p.score, u.name) x;
-- T7
set explain on;
set planonly on;
select p.id k, count(*) a1, sum(p.score) a2, max(p.kind) a3
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    group by p.id;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id k, count(*) a1, sum(p.score) a2, max(p.kind) a3
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    group by p.id) x
  into :a0, :a1, :a2, :a3;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id k, count(*) a1, sum(p.score) a2, max(p.kind) a3
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    where rand() >= 0
    group by p.id) x
  into :b0, :b1, :b2, :b3;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1)) then
    exception e_diff 'T7: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T7', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id k, count(*) a1, sum(p.score) a2, max(p.kind) a3
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    group by p.id) x;
-- T8
set explain on;
set planonly on;
select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5, count(distinct c.flag) a6
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    where p.id between 100 and 160
    group by p.id;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision; declare a5 double precision; declare a6 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision; declare b5 double precision; declare b6 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5, count(distinct c.flag) a6
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    where p.id between 100 and 160
    group by p.id) x
  into :a0, :a1, :a2, :a3, :a4, :a5, :a6;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5, count(distinct c.flag) a6
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    where p.id between 100 and 160 and rand() >= 0
    group by p.id) x
  into :b0, :b1, :b2, :b3, :b4, :b5, :b6;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1) or abs(a5 - b5) > 1e-9 * maxvalue(abs(a5), 1) or abs(a6 - b6) > 1e-9 * maxvalue(abs(a6), 1)) then
    exception e_diff 'T8: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T8', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5, count(distinct c.flag) a6
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    where p.id between 100 and 160
    group by p.id) x;
-- T9
set explain on;
set planonly on;
select p.id || '|' || u.name k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5
    from p join u on u.id = p.owner left join c on c.pid = p.id left join v on v.pid = p.id
    group by p.id, u.name;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision; declare a5 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision; declare b5 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.id || '|' || u.name k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5
    from p join u on u.id = p.owner left join c on c.pid = p.id left join v on v.pid = p.id
    group by p.id, u.name) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.id || '|' || u.name k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5
    from p join u on u.id = p.owner left join c on c.pid = p.id left join v on v.pid = p.id
    where rand() >= 0
    group by p.id, u.name) x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1) or abs(a5 - b5) > 1e-9 * maxvalue(abs(a5), 1)) then
    exception e_diff 'T9: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T9', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.id || '|' || u.name k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5
    from p join u on u.id = p.owner left join c on c.pid = p.id left join v on v.pid = p.id
    group by p.id, u.name) x;
-- T10
set explain on;
set planonly on;
select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    group by p.id
    having count(c.id) > 2 and sum(v.amount) > 100;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision; declare a5 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision; declare b5 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    group by p.id
    having count(c.id) > 2 and sum(v.amount) > 100) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    where rand() >= 0
    group by p.id
    having count(c.id) > 2 and sum(v.amount) > 100) x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1) or abs(a5 - b5) > 1e-9 * maxvalue(abs(a5), 1)) then
    exception e_diff 'T10: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T10', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    group by p.id
    having count(c.id) > 2 and sum(v.amount) > 100) x;
-- T11
set explain on;
set planonly on;
select p.grp k, count(*) a1, count(c.id) a2, sum(c.val) a3, min(c.val) a4, count(v.id) a5, sum(v.amount) a6, count(distinct v.kind) a7
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    group by p.grp;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision; declare a5 double precision; declare a6 double precision; declare a7 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision; declare b5 double precision; declare b6 double precision; declare b7 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a7, 0)), 0)
  from (select p.grp k, count(*) a1, count(c.id) a2, sum(c.val) a3, min(c.val) a4, count(v.id) a5, sum(v.amount) a6, count(distinct v.kind) a7
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    group by p.grp) x
  into :a0, :a1, :a2, :a3, :a4, :a5, :a6, :a7;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a7, 0)), 0)
  from (select p.grp k, count(*) a1, count(c.id) a2, sum(c.val) a3, min(c.val) a4, count(v.id) a5, sum(v.amount) a6, count(distinct v.kind) a7
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    where rand() >= 0
    group by p.grp) x
  into :b0, :b1, :b2, :b3, :b4, :b5, :b6, :b7;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1) or abs(a5 - b5) > 1e-9 * maxvalue(abs(a5), 1) or abs(a6 - b6) > 1e-9 * maxvalue(abs(a6), 1) or abs(a7 - b7) > 1e-9 * maxvalue(abs(a7), 1)) then
    exception e_diff 'T11: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T11', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a7, 0)), 0)
  from (select p.grp k, count(*) a1, count(c.id) a2, sum(c.val) a3, min(c.val) a4, count(v.id) a5, sum(v.amount) a6, count(distinct v.kind) a7
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    group by p.grp) x;
-- T12
set explain on;
set planonly on;
select p.id k, count(*) a1, count(e.id) a2, max(e.id) a3, count(h.id) a4, min(h.id) a5, count(distinct h.id) a6
    from p left join e on e.pid = p.id left join h on h.pid = p.id
    group by p.id;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision; declare a5 double precision; declare a6 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision; declare b5 double precision; declare b6 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0)
  from (select p.id k, count(*) a1, count(e.id) a2, max(e.id) a3, count(h.id) a4, min(h.id) a5, count(distinct h.id) a6
    from p left join e on e.pid = p.id left join h on h.pid = p.id
    group by p.id) x
  into :a0, :a1, :a2, :a3, :a4, :a5, :a6;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0)
  from (select p.id k, count(*) a1, count(e.id) a2, max(e.id) a3, count(h.id) a4, min(h.id) a5, count(distinct h.id) a6
    from p left join e on e.pid = p.id left join h on h.pid = p.id
    where rand() >= 0
    group by p.id) x
  into :b0, :b1, :b2, :b3, :b4, :b5, :b6;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1) or abs(a5 - b5) > 1e-9 * maxvalue(abs(a5), 1) or abs(a6 - b6) > 1e-9 * maxvalue(abs(a6), 1)) then
    exception e_diff 'T12: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T12', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0)
  from (select p.id k, count(*) a1, count(e.id) a2, max(e.id) a3, count(h.id) a4, min(h.id) a5, count(distinct h.id) a6
    from p left join e on e.pid = p.id left join h on h.pid = p.id
    group by p.id) x;
-- T17
set explain on;
set planonly on;
select count(*) a1, count(c.id) a2, sum(c.val) a3, count(distinct c.flag) a4, max(c.id) a5
    from p left join c on c.pid = p.id
    where p.score < 20;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision; declare a5 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision; declare b5 double precision;
begin
  select count(*), coalesce(sum(1 * coalesce(x.a1, 0)), 0), coalesce(sum(1 * coalesce(x.a2, 0)), 0), coalesce(sum(1 * coalesce(x.a3, 0)), 0), coalesce(sum(1 * coalesce(x.a4, 0)), 0), coalesce(sum(1 * coalesce(x.a5, 0)), 0)
  from (select count(*) a1, count(c.id) a2, sum(c.val) a3, count(distinct c.flag) a4, max(c.id) a5
    from p left join c on c.pid = p.id
    where p.score < 20) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), coalesce(sum(1 * coalesce(x.a1, 0)), 0), coalesce(sum(1 * coalesce(x.a2, 0)), 0), coalesce(sum(1 * coalesce(x.a3, 0)), 0), coalesce(sum(1 * coalesce(x.a4, 0)), 0), coalesce(sum(1 * coalesce(x.a5, 0)), 0)
  from (select count(*) a1, count(c.id) a2, sum(c.val) a3, count(distinct c.flag) a4, max(c.id) a5
    from p left join c on c.pid = p.id
    where p.score < 20 and rand() >= 0) x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1) or abs(a5 - b5) > 1e-9 * maxvalue(abs(a5), 1)) then
    exception e_diff 'T17: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T17', count(*), coalesce(sum(1 * coalesce(x.a1, 0)), 0), coalesce(sum(1 * coalesce(x.a2, 0)), 0), coalesce(sum(1 * coalesce(x.a3, 0)), 0), coalesce(sum(1 * coalesce(x.a4, 0)), 0), coalesce(sum(1 * coalesce(x.a5, 0)), 0)
  from (select count(*) a1, count(c.id) a2, sum(c.val) a3, count(distinct c.flag) a4, max(c.id) a5
    from p left join c on c.pid = p.id
    where p.score < 20) x;
-- T18
set explain on;
set planonly on;
select count(*) a1, count(c.id) a2, sum(c.val) a3, max(v.id) a4, count(v.id) a5, sum(distinct v.kind) a6
    from p join u on u.id = p.owner left join c on c.pid = p.id left join v on v.pid = p.id
    where u.id < 20;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision; declare a5 double precision; declare a6 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision; declare b5 double precision; declare b6 double precision;
begin
  select count(*), coalesce(sum(1 * coalesce(x.a1, 0)), 0), coalesce(sum(1 * coalesce(x.a2, 0)), 0), coalesce(sum(1 * coalesce(x.a3, 0)), 0), coalesce(sum(1 * coalesce(x.a4, 0)), 0), coalesce(sum(1 * coalesce(x.a5, 0)), 0), coalesce(sum(1 * coalesce(x.a6, 0)), 0)
  from (select count(*) a1, count(c.id) a2, sum(c.val) a3, max(v.id) a4, count(v.id) a5, sum(distinct v.kind) a6
    from p join u on u.id = p.owner left join c on c.pid = p.id left join v on v.pid = p.id
    where u.id < 20) x
  into :a0, :a1, :a2, :a3, :a4, :a5, :a6;
  select count(*), coalesce(sum(1 * coalesce(x.a1, 0)), 0), coalesce(sum(1 * coalesce(x.a2, 0)), 0), coalesce(sum(1 * coalesce(x.a3, 0)), 0), coalesce(sum(1 * coalesce(x.a4, 0)), 0), coalesce(sum(1 * coalesce(x.a5, 0)), 0), coalesce(sum(1 * coalesce(x.a6, 0)), 0)
  from (select count(*) a1, count(c.id) a2, sum(c.val) a3, max(v.id) a4, count(v.id) a5, sum(distinct v.kind) a6
    from p join u on u.id = p.owner left join c on c.pid = p.id left join v on v.pid = p.id
    where u.id < 20 and rand() >= 0) x
  into :b0, :b1, :b2, :b3, :b4, :b5, :b6;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1) or abs(a5 - b5) > 1e-9 * maxvalue(abs(a5), 1) or abs(a6 - b6) > 1e-9 * maxvalue(abs(a6), 1)) then
    exception e_diff 'T18: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T18', count(*), coalesce(sum(1 * coalesce(x.a1, 0)), 0), coalesce(sum(1 * coalesce(x.a2, 0)), 0), coalesce(sum(1 * coalesce(x.a3, 0)), 0), coalesce(sum(1 * coalesce(x.a4, 0)), 0), coalesce(sum(1 * coalesce(x.a5, 0)), 0), coalesce(sum(1 * coalesce(x.a6, 0)), 0)
  from (select count(*) a1, count(c.id) a2, sum(c.val) a3, max(v.id) a4, count(v.id) a5, sum(distinct v.kind) a6
    from p join u on u.id = p.owner left join c on c.pid = p.id left join v on v.pid = p.id
    where u.id < 20) x;
-- T13
set explain on;
set planonly on;
select p.id k, count(*) a1, sum(c.val + p.score) a2, count(v.id) a3, sum(v.amount) a4, count(h.id) a5, max(h.id) a6
    from p left join c on c.pid = p.id left join v on v.pid = p.id left join h on h.pid = p.id
    group by p.id;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision; declare a5 double precision; declare a6 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision; declare b5 double precision; declare b6 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0)
  from (select p.id k, count(*) a1, sum(c.val + p.score) a2, count(v.id) a3, sum(v.amount) a4, count(h.id) a5, max(h.id) a6
    from p left join c on c.pid = p.id left join v on v.pid = p.id left join h on h.pid = p.id
    group by p.id) x
  into :a0, :a1, :a2, :a3, :a4, :a5, :a6;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0)
  from (select p.id k, count(*) a1, sum(c.val + p.score) a2, count(v.id) a3, sum(v.amount) a4, count(h.id) a5, max(h.id) a6
    from p left join c on c.pid = p.id left join v on v.pid = p.id left join h on h.pid = p.id
    where rand() >= 0
    group by p.id) x
  into :b0, :b1, :b2, :b3, :b4, :b5, :b6;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1) or abs(a5 - b5) > 1e-9 * maxvalue(abs(a5), 1) or abs(a6 - b6) > 1e-9 * maxvalue(abs(a6), 1)) then
    exception e_diff 'T13: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T13', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0)
  from (select p.id k, count(*) a1, sum(c.val + p.score) a2, count(v.id) a3, sum(v.amount) a4, count(h.id) a5, max(h.id) a6
    from p left join c on c.pid = p.id left join v on v.pid = p.id left join h on h.pid = p.id
    group by p.id) x;
-- T14
set explain on;
set planonly on;
select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5, count(h.id) a6, max(h.id) a7
    from p left join c on c.pid = p.id left join v on v.pid = c.id + 3 left join h on h.pid = p.id
    group by p.id;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision; declare a5 double precision; declare a6 double precision; declare a7 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision; declare b5 double precision; declare b6 double precision; declare b7 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a7, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5, count(h.id) a6, max(h.id) a7
    from p left join c on c.pid = p.id left join v on v.pid = c.id + 3 left join h on h.pid = p.id
    group by p.id) x
  into :a0, :a1, :a2, :a3, :a4, :a5, :a6, :a7;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a7, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5, count(h.id) a6, max(h.id) a7
    from p left join c on c.pid = p.id left join v on v.pid = c.id + 3 left join h on h.pid = p.id
    where rand() >= 0
    group by p.id) x
  into :b0, :b1, :b2, :b3, :b4, :b5, :b6, :b7;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1) or abs(a5 - b5) > 1e-9 * maxvalue(abs(a5), 1) or abs(a6 - b6) > 1e-9 * maxvalue(abs(a6), 1) or abs(a7 - b7) > 1e-9 * maxvalue(abs(a7), 1)) then
    exception e_diff 'T14: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T14', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a7, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5, count(h.id) a6, max(h.id) a7
    from p left join c on c.pid = p.id left join v on v.pid = c.id + 3 left join h on h.pid = p.id
    group by p.id) x;
-- T15
set explain on;
set planonly on;
select p.id k, count(*) a1, count(c.id) a2, count(v.id) a3, sum(v.amount) a4, count(h.id) a5, max(h.id) a6
    from p left join c on c.pid = p.id left join v on v.pid = p.id left join h on h.pid = p.id
    where c.id is null
    group by p.id;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision; declare a5 double precision; declare a6 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision; declare b5 double precision; declare b6 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, count(v.id) a3, sum(v.amount) a4, count(h.id) a5, max(h.id) a6
    from p left join c on c.pid = p.id left join v on v.pid = p.id left join h on h.pid = p.id
    where c.id is null
    group by p.id) x
  into :a0, :a1, :a2, :a3, :a4, :a5, :a6;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, count(v.id) a3, sum(v.amount) a4, count(h.id) a5, max(h.id) a6
    from p left join c on c.pid = p.id left join v on v.pid = p.id left join h on h.pid = p.id
    where c.id is null and rand() >= 0
    group by p.id) x
  into :b0, :b1, :b2, :b3, :b4, :b5, :b6;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1) or abs(a5 - b5) > 1e-9 * maxvalue(abs(a5), 1) or abs(a6 - b6) > 1e-9 * maxvalue(abs(a6), 1)) then
    exception e_diff 'T15: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T15', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, count(v.id) a3, sum(v.amount) a4, count(h.id) a5, max(h.id) a6
    from p left join c on c.pid = p.id left join v on v.pid = p.id left join h on h.pid = p.id
    where c.id is null
    group by p.id) x;
-- T16
set explain on;
set planonly on;
select p.id || '|' || coalesce(c.flag, -1) k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5, count(h.id) a6, max(h.id) a7
    from p left join c on c.pid = p.id left join v on v.pid = p.id left join h on h.pid = p.id
    group by p.id, c.flag;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision; declare a5 double precision; declare a6 double precision; declare a7 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision; declare b5 double precision; declare b6 double precision; declare b7 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a7, 0)), 0)
  from (select p.id || '|' || coalesce(c.flag, -1) k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5, count(h.id) a6, max(h.id) a7
    from p left join c on c.pid = p.id left join v on v.pid = p.id left join h on h.pid = p.id
    group by p.id, c.flag) x
  into :a0, :a1, :a2, :a3, :a4, :a5, :a6, :a7;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a7, 0)), 0)
  from (select p.id || '|' || coalesce(c.flag, -1) k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5, count(h.id) a6, max(h.id) a7
    from p left join c on c.pid = p.id left join v on v.pid = p.id left join h on h.pid = p.id
    where rand() >= 0
    group by p.id, c.flag) x
  into :b0, :b1, :b2, :b3, :b4, :b5, :b6, :b7;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1) or abs(a5 - b5) > 1e-9 * maxvalue(abs(a5), 1) or abs(a6 - b6) > 1e-9 * maxvalue(abs(a6), 1) or abs(a7 - b7) > 1e-9 * maxvalue(abs(a7), 1)) then
    exception e_diff 'T16: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T16', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a6, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a7, 0)), 0)
  from (select p.id || '|' || coalesce(c.flag, -1) k, count(*) a1, count(c.id) a2, sum(c.val) a3, count(v.id) a4, sum(v.amount) a5, count(h.id) a6, max(h.id) a7
    from p left join c on c.pid = p.id left join v on v.pid = p.id left join h on h.pid = p.id
    group by p.id, c.flag) x;
-- T19
set explain on;
set planonly on;
select p.id k, count(*) a1, sum(p.score) a2, max(p.kind) a3
    from p left join c on c.pid = p.id
    group by p.id;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id k, count(*) a1, sum(p.score) a2, max(p.kind) a3
    from p left join c on c.pid = p.id
    group by p.id) x
  into :a0, :a1, :a2, :a3;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id k, count(*) a1, sum(p.score) a2, max(p.kind) a3
    from p left join c on c.pid = p.id
    where rand() >= 0
    group by p.id) x
  into :b0, :b1, :b2, :b3;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1)) then
    exception e_diff 'T19: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T19', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id k, count(*) a1, sum(p.score) a2, max(p.kind) a3
    from p left join c on c.pid = p.id
    group by p.id) x;
-- T20
set explain on;
set planonly on;
select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, max(c.id) a4, sum(p.score) a5
    from p left join c on c.pid = p.id
    group by p.id;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision; declare a5 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision; declare b5 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, max(c.id) a4, sum(p.score) a5
    from p left join c on c.pid = p.id
    group by p.id) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, max(c.id) a4, sum(p.score) a5
    from p left join c on c.pid = p.id
    where rand() >= 0
    group by p.id) x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1) or abs(a5 - b5) > 1e-9 * maxvalue(abs(a5), 1)) then
    exception e_diff 'T20: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T20', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, sum(c.val) a3, max(c.id) a4, sum(p.score) a5
    from p left join c on c.pid = p.id
    group by p.id) x;
-- T21
set explain on;
set planonly on;
select p.id k, count(*) a1, count(c.id) a2, count(v.id) a3, sum(v.amount) a4
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    where c.id is null
    group by p.id;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, count(v.id) a3, sum(v.amount) a4
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    where c.id is null
    group by p.id) x
  into :a0, :a1, :a2, :a3, :a4;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, count(v.id) a3, sum(v.amount) a4
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    where c.id is null and rand() >= 0
    group by p.id) x
  into :b0, :b1, :b2, :b3, :b4;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1)) then
    exception e_diff 'T21: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'T21', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select p.id k, count(*) a1, count(c.id) a2, count(v.id) a3, sum(v.amount) a4
    from p left join c on c.pid = p.id left join v on v.pid = p.id
    where c.id is null
    group by p.id) x;
commit;
drop database;
