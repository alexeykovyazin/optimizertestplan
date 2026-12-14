-- Test 114: the first groups below the joins (the note 4.113).
--
--   select p.id, p.score, count(c.id) from p left join c on c.pid = p.id
--     where p.score >= 100 group by p.id, p.score
--     order by p.score desc, p.id fetch first 100 rows only
--
-- Every group is one row of P (its primary key is in GROUP BY), the left joins keep the rows of P, the sort
-- reads P only. So the first 100 groups are the groups of the first 100 rows of P by the same sort: P is
-- cut before the joins, and 100 rows are joined and grouped, not all of them.
-- Found on the SQLStorm queries 11978 and 10412.
--
-- The same tables are made in two databases:
--   "tstrv15"  - the default settings;
--   "tstrv15n" - GroupTopNPushdown = false: no query is rewritten.
-- Every case checks itself: the query is compared with the same query that has "rand() >= 0" in WHERE. The
-- condition is always true and not deterministic, so the rule is off for that query. A difference raises
-- the exception E_DIFF and the test fails. The sort of every case ends with the primary key of P: the
-- order of the rows is defined, the two queries must return the same rows.
-- The explained plan of every case is printed for the reader: with the rule there is a second
-- "First N Records" over "Top N Sort" (or over an index walk) right above the table P.
--
-- The rule works:
--   G1  - the shape of the SQLStorm query 11978: three left joins, a second condition in ON;
--   G2  - the shape of the SQLStorm query 10412: five left joins, three sort items;
--   G3  - OFFSET and FETCH NEXT: the table is cut at OFFSET + FETCH rows;
--   G5  - a grouping item reads another table: a row of P has several groups. The groups of one post
--         have the same place in the sort, so the case checks only the columns of P;
--   G6  - a primary key of two columns;
--   G7  - the null-supplying side is a derived table;
--   G8  - ROWS 5 TO 24;
--   G9  - FIRST / SKIP, an ascending and a descending sort item, NULLS LAST;
--   G10 - COUNT(DISTINCT): the aggregation reads sorted rows. The sort by the grouping key is right above
--         the first left join: it sorts the joined rows of the first rows of P, not the rows of all the joins.
-- The rule is not needed:
--   G4  - no WHERE, the sort by the primary key, which is the grouping key: the groups come sorted from the
--         aggregation and FIRST stops it;
-- The rule must not work, the result must be the same:
--   R1  - HAVING: the groups are filtered after the aggregation;
--   R2  - the sort by an aggregate;
--   R3  - a sort item reads another table;
--   R4  - the primary key is not in GROUP BY;
--   R5  - an inner join in the chain: it can drop the rows of P;
--   R6  - WHERE reads another table;
--   R7  - DISTINCT over the groups;
--   R8  - a part of the primary key of two columns in GROUP BY.
set bail on;

create database 'tstrv15' user SYSDBA default character set utf8;
create exception e_diff 'the result differs';
create table u (id int not null, name varchar(40), rep int);
create table p (id int not null, owner int, score int, kind int, grp int, views int);
create table c (id int not null, pid int, flag int, val int);
create table v (id int not null, pid int, kind int, amount double precision);
create table b (id int not null, uid int);
create table h (id int not null, pid int, dt timestamp);
create table pp (a int not null, b int not null, score int);
create table cc (id int not null, a int, b int, val int);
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
    -- every 9th post has no owner, every 11th owner is not a user, every 13th post has no views
    insert into p values (:i, iif(mod(:i, 9) = 0, null, iif(mod(:i, 11) = 0, 5000 + :i, mod(:i * 13, 900) + 1)),
      mod(:i * 31, 1000), mod(:i, 5) + 1, mod(:i, 37), iif(mod(:i, 13) = 0, null, mod(:i * 97, 5000)));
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
  -- the table with the primary key of two columns: 3000 rows, 0..3 children each
  i = 1;
  n = 0;
  while (i <= 3000) do begin
    insert into pp values (mod(:i, 60), :i / 60, mod(:i * 31, 500));
    j = 0;
    while (j < mod(:i * 5, 4)) do begin
      n = n + 1;
      insert into cc values (:n, mod(:i, 60), :i / 60, mod(:n * 17, 100));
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
alter table pp add constraint pk_pp primary key (a, b);
alter table cc add constraint pk_cc primary key (id);
create index c_pid on c (pid);
create index v_pid on v (pid);
create index b_uid on b (uid);
create index h_pid on h (pid);
create index cc_ab on cc (a, b);
commit;
-- G1
set explain on;
set planonly on;
select p.id || '|' || coalesce(u.name, '~') k, count(c.id) a1, avg(v.amount) a2, count(v.id) a3, max(p.score) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid and v.kind = 8
    where p.score >= 100
    group by p.id, p.score, p.views, u.name
    order by p.views desc nulls first, p.id
    fetch first 100 rows only;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select p.id || '|' || coalesce(u.name, '~') k, count(c.id) a1, avg(v.amount) a2, count(v.id) a3, max(p.score) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid and v.kind = 8
    where p.score >= 100
    group by p.id, p.score, p.views, u.name
    order by p.views desc nulls first, p.id
    fetch first 100 rows only) x
  into :a0, :a1, :a2, :a3, :a4;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select p.id || '|' || coalesce(u.name, '~') k, count(c.id) a1, avg(v.amount) a2, count(v.id) a3, max(p.score) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid and v.kind = 8
    where p.score >= 100 and rand() >= 0
    group by p.id, p.score, p.views, u.name
    order by p.views desc nulls first, p.id
    fetch first 100 rows only) x
  into :b0, :b1, :b2, :b3, :b4;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1)) then
    exception e_diff 'G1: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'G1', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select p.id || '|' || coalesce(u.name, '~') k, count(c.id) a1, avg(v.amount) a2, count(v.id) a3, max(p.score) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid and v.kind = 8
    where p.score >= 100
    group by p.id, p.score, p.views, u.name
    order by p.views desc nulls first, p.id
    fetch first 100 rows only) x;
-- G2
set explain on;
set planonly on;
select p.id || '|' || coalesce(u.name, '~') k, count(c.id) a1, count(v.id) a2, count(b.id) a3, max(datediff(minute from timestamp '2024-01-01 00:00:00' to h.dt)) a4, max(p.score) a5
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid left join b on u.id = b.uid left join h on p.id = h.pid
    where p.score >= 300
    group by p.id, p.score, p.views, u.name
    order by p.score desc nulls first, p.views desc nulls first, p.id desc
    fetch first 50 rows only;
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
    group by p.id, p.score, p.views, u.name
    order by p.score desc nulls first, p.views desc nulls first, p.id desc
    fetch first 50 rows only) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.id || '|' || coalesce(u.name, '~') k, count(c.id) a1, count(v.id) a2, count(b.id) a3, max(datediff(minute from timestamp '2024-01-01 00:00:00' to h.dt)) a4, max(p.score) a5
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid left join b on u.id = b.uid left join h on p.id = h.pid
    where p.score >= 300 and rand() >= 0
    group by p.id, p.score, p.views, u.name
    order by p.score desc nulls first, p.views desc nulls first, p.id desc
    fetch first 50 rows only) x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1) or abs(a5 - b5) > 1e-9 * maxvalue(abs(a5), 1)) then
    exception e_diff 'G2: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'G2', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.id || '|' || coalesce(u.name, '~') k, count(c.id) a1, count(v.id) a2, count(b.id) a3, max(datediff(minute from timestamp '2024-01-01 00:00:00' to h.dt)) a4, max(p.score) a5
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid left join b on u.id = b.uid left join h on p.id = h.pid
    where p.score >= 300
    group by p.id, p.score, p.views, u.name
    order by p.score desc nulls first, p.views desc nulls first, p.id desc
    fetch first 50 rows only) x;
-- G3
set explain on;
set planonly on;
select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3, sum(v.amount) a4, count(*) a5
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.kind <> 3
    group by p.id, p.score
    order by p.score desc, p.id
    offset 30 rows fetch next 20 rows only;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision; declare a5 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision; declare b5 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3, sum(v.amount) a4, count(*) a5
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.kind <> 3
    group by p.id, p.score
    order by p.score desc, p.id
    offset 30 rows fetch next 20 rows only) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3, sum(v.amount) a4, count(*) a5
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.kind <> 3 and rand() >= 0
    group by p.id, p.score
    order by p.score desc, p.id
    offset 30 rows fetch next 20 rows only) x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1) or abs(a5 - b5) > 1e-9 * maxvalue(abs(a5), 1)) then
    exception e_diff 'G3: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'G3', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3, sum(v.amount) a4, count(*) a5
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.kind <> 3
    group by p.id, p.score
    order by p.score desc, p.id
    offset 30 rows fetch next 20 rows only) x;
-- G4
set explain on;
set planonly on;
select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3, count(*) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    group by p.id
    order by p.id desc
    fetch first 25 rows only;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3, count(*) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    group by p.id
    order by p.id desc
    fetch first 25 rows only) x
  into :a0, :a1, :a2, :a3, :a4;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3, count(*) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where rand() >= 0
    group by p.id
    order by p.id desc
    fetch first 25 rows only) x
  into :b0, :b1, :b2, :b3, :b4;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1)) then
    exception e_diff 'G4: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'G4', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3, count(*) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    group by p.id
    order by p.id desc
    fetch first 25 rows only) x;
-- G5
set explain on;
set planonly on;
select p.id k, max(p.score) a1, max(p.kind) a2
    from p left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 990
    group by p.id, p.score, c.flag
    order by p.score desc, p.id
    fetch first 120 rows only;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0)
  from (select p.id k, max(p.score) a1, max(p.kind) a2
    from p left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 990
    group by p.id, p.score, c.flag
    order by p.score desc, p.id
    fetch first 120 rows only) x
  into :a0, :a1, :a2;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0)
  from (select p.id k, max(p.score) a1, max(p.kind) a2
    from p left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 990 and rand() >= 0
    group by p.id, p.score, c.flag
    order by p.score desc, p.id
    fetch first 120 rows only) x
  into :b0, :b1, :b2;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1)) then
    exception e_diff 'G5: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2;
end^
set term ;^
select 'G5', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0)
  from (select p.id k, max(p.score) a1, max(p.kind) a2
    from p left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 990
    group by p.id, p.score, c.flag
    order by p.score desc, p.id
    fetch first 120 rows only) x;
-- G6
set explain on;
set planonly on;
select pp.a || '|' || pp.b k, count(cc.id) a1, sum(cc.val) a2, max(pp.score) a3, count(*) a4
    from pp left join cc on cc.a = pp.a and cc.b = pp.b
    where pp.score < 400
    group by pp.a, pp.b, pp.score
    order by pp.score desc, pp.b, pp.a
    fetch first 40 rows only;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select pp.a || '|' || pp.b k, count(cc.id) a1, sum(cc.val) a2, max(pp.score) a3, count(*) a4
    from pp left join cc on cc.a = pp.a and cc.b = pp.b
    where pp.score < 400
    group by pp.a, pp.b, pp.score
    order by pp.score desc, pp.b, pp.a
    fetch first 40 rows only) x
  into :a0, :a1, :a2, :a3, :a4;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select pp.a || '|' || pp.b k, count(cc.id) a1, sum(cc.val) a2, max(pp.score) a3, count(*) a4
    from pp left join cc on cc.a = pp.a and cc.b = pp.b
    where pp.score < 400 and rand() >= 0
    group by pp.a, pp.b, pp.score
    order by pp.score desc, pp.b, pp.a
    fetch first 40 rows only) x
  into :b0, :b1, :b2, :b3, :b4;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1)) then
    exception e_diff 'G6: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'G6', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select pp.a || '|' || pp.b k, count(cc.id) a1, sum(cc.val) a2, max(pp.score) a3, count(*) a4
    from pp left join cc on cc.a = pp.a and cc.b = pp.b
    where pp.score < 400
    group by pp.a, pp.b, pp.score
    order by pp.score desc, pp.b, pp.a
    fetch first 40 rows only) x;
-- G7
set explain on;
set planonly on;
select p.id k, count(d.id) a1, sum(d.val) a2, count(v.id) a3, count(*) a4
    from p left join (select c.id, c.pid, c.val from c where c.val > 10) d on d.pid = p.id left join v on v.pid = p.id
    where p.grp < 30
    group by p.id, p.views
    order by p.views desc nulls last, p.id
    fetch first 60 rows only;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select p.id k, count(d.id) a1, sum(d.val) a2, count(v.id) a3, count(*) a4
    from p left join (select c.id, c.pid, c.val from c where c.val > 10) d on d.pid = p.id left join v on v.pid = p.id
    where p.grp < 30
    group by p.id, p.views
    order by p.views desc nulls last, p.id
    fetch first 60 rows only) x
  into :a0, :a1, :a2, :a3, :a4;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select p.id k, count(d.id) a1, sum(d.val) a2, count(v.id) a3, count(*) a4
    from p left join (select c.id, c.pid, c.val from c where c.val > 10) d on d.pid = p.id left join v on v.pid = p.id
    where p.grp < 30 and rand() >= 0
    group by p.id, p.views
    order by p.views desc nulls last, p.id
    fetch first 60 rows only) x
  into :b0, :b1, :b2, :b3, :b4;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1)) then
    exception e_diff 'G7: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'G7', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select p.id k, count(d.id) a1, sum(d.val) a2, count(v.id) a3, count(*) a4
    from p left join (select c.id, c.pid, c.val from c where c.val > 10) d on d.pid = p.id left join v on v.pid = p.id
    where p.grp < 30
    group by p.id, p.views
    order by p.views desc nulls last, p.id
    fetch first 60 rows only) x;
-- G8
set explain on;
set planonly on;
select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3, sum(v.amount) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score between 200 and 800
    group by p.id, p.score
    order by p.score, p.id
    rows 5 to 24;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3, sum(v.amount) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score between 200 and 800
    group by p.id, p.score
    order by p.score, p.id
    rows 5 to 24) x
  into :a0, :a1, :a2, :a3, :a4;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3, sum(v.amount) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score between 200 and 800 and rand() >= 0
    group by p.id, p.score
    order by p.score, p.id
    rows 5 to 24) x
  into :b0, :b1, :b2, :b3, :b4;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1)) then
    exception e_diff 'G8: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'G8', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3, sum(v.amount) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score between 200 and 800
    group by p.id, p.score
    order by p.score, p.id
    rows 5 to 24) x;
-- G9
set explain on;
set planonly on;
select first 15 skip 7 p.id k, count(c.id) a1, min(c.val) a2, count(v.id) a3, max(v.amount) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    group by p.id, p.kind, p.views
    order by p.kind, p.views desc nulls last, p.id;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select first 15 skip 7 p.id k, count(c.id) a1, min(c.val) a2, count(v.id) a3, max(v.amount) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    group by p.id, p.kind, p.views
    order by p.kind, p.views desc nulls last, p.id) x
  into :a0, :a1, :a2, :a3, :a4;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select first 15 skip 7 p.id k, count(c.id) a1, min(c.val) a2, count(v.id) a3, max(v.amount) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where rand() >= 0
    group by p.id, p.kind, p.views
    order by p.kind, p.views desc nulls last, p.id) x
  into :b0, :b1, :b2, :b3, :b4;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1)) then
    exception e_diff 'G9: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'G9', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select first 15 skip 7 p.id k, count(c.id) a1, min(c.val) a2, count(v.id) a3, max(v.amount) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    group by p.id, p.kind, p.views
    order by p.kind, p.views desc nulls last, p.id) x;
-- G10
set explain on;
set planonly on;
select p.id k, count(distinct c.id) a1, count(distinct v.id) a2, max(p.score) a3
    from p left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100
    group by p.id, p.score
    order by p.score desc, p.id
    fetch first 30 rows only;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id k, count(distinct c.id) a1, count(distinct v.id) a2, max(p.score) a3
    from p left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100
    group by p.id, p.score
    order by p.score desc, p.id
    fetch first 30 rows only) x
  into :a0, :a1, :a2, :a3;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id k, count(distinct c.id) a1, count(distinct v.id) a2, max(p.score) a3
    from p left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100 and rand() >= 0
    group by p.id, p.score
    order by p.score desc, p.id
    fetch first 30 rows only) x
  into :b0, :b1, :b2, :b3;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1)) then
    exception e_diff 'G10: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'G10', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id k, count(distinct c.id) a1, count(distinct v.id) a2, max(p.score) a3
    from p left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100
    group by p.id, p.score
    order by p.score desc, p.id
    fetch first 30 rows only) x;
-- R1
set explain on;
set planonly on;
select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100
    group by p.id, p.score
    having count(c.id) > 2
    order by p.score desc, p.id
    fetch first 100 rows only;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100
    group by p.id, p.score
    having count(c.id) > 2
    order by p.score desc, p.id
    fetch first 100 rows only) x
  into :a0, :a1, :a2, :a3;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100 and rand() >= 0
    group by p.id, p.score
    having count(c.id) > 2
    order by p.score desc, p.id
    fetch first 100 rows only) x
  into :b0, :b1, :b2, :b3;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1)) then
    exception e_diff 'R1: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'R1', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100
    group by p.id, p.score
    having count(c.id) > 2
    order by p.score desc, p.id
    fetch first 100 rows only) x;
-- R2
set explain on;
set planonly on;
select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100
    group by p.id, p.score
    order by count(c.id) desc, p.id
    fetch first 100 rows only;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100
    group by p.id, p.score
    order by count(c.id) desc, p.id
    fetch first 100 rows only) x
  into :a0, :a1, :a2, :a3;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100 and rand() >= 0
    group by p.id, p.score
    order by count(c.id) desc, p.id
    fetch first 100 rows only) x
  into :b0, :b1, :b2, :b3;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1)) then
    exception e_diff 'R2: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'R2', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100
    group by p.id, p.score
    order by count(c.id) desc, p.id
    fetch first 100 rows only) x;
-- R3
set explain on;
set planonly on;
select p.id || '|' || coalesce(u.name, '~') k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100
    group by p.id, p.score, u.name
    order by u.name nulls last, p.id
    fetch first 100 rows only;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id || '|' || coalesce(u.name, '~') k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100
    group by p.id, p.score, u.name
    order by u.name nulls last, p.id
    fetch first 100 rows only) x
  into :a0, :a1, :a2, :a3;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id || '|' || coalesce(u.name, '~') k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100 and rand() >= 0
    group by p.id, p.score, u.name
    order by u.name nulls last, p.id
    fetch first 100 rows only) x
  into :b0, :b1, :b2, :b3;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1)) then
    exception e_diff 'R3: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'R3', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id || '|' || coalesce(u.name, '~') k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100
    group by p.id, p.score, u.name
    order by u.name nulls last, p.id
    fetch first 100 rows only) x;
-- R4
set explain on;
set planonly on;
select p.score k, count(c.id) a1, sum(c.val) a2, count(v.id) a3, count(*) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    group by p.score
    order by p.score desc
    fetch first 10 rows only;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select p.score k, count(c.id) a1, sum(c.val) a2, count(v.id) a3, count(*) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    group by p.score
    order by p.score desc
    fetch first 10 rows only) x
  into :a0, :a1, :a2, :a3, :a4;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select p.score k, count(c.id) a1, sum(c.val) a2, count(v.id) a3, count(*) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where rand() >= 0
    group by p.score
    order by p.score desc
    fetch first 10 rows only) x
  into :b0, :b1, :b2, :b3, :b4;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1)) then
    exception e_diff 'R4: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'R4', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select p.score k, count(c.id) a1, sum(c.val) a2, count(v.id) a3, count(*) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    group by p.score
    order by p.score desc
    fetch first 10 rows only) x;
-- R5
set explain on;
set planonly on;
select p.id || '|' || u.name k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100
    group by p.id, p.score, u.name
    order by p.score desc, p.id
    fetch first 100 rows only;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id || '|' || u.name k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100
    group by p.id, p.score, u.name
    order by p.score desc, p.id
    fetch first 100 rows only) x
  into :a0, :a1, :a2, :a3;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id || '|' || u.name k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100 and rand() >= 0
    group by p.id, p.score, u.name
    order by p.score desc, p.id
    fetch first 100 rows only) x
  into :b0, :b1, :b2, :b3;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1)) then
    exception e_diff 'R5: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'R5', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id || '|' || u.name k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100
    group by p.id, p.score, u.name
    order by p.score desc, p.id
    fetch first 100 rows only) x;
-- R6
set explain on;
set planonly on;
select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100 and u.rep > 5
    group by p.id, p.score
    order by p.score desc, p.id
    fetch first 100 rows only;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100 and u.rep > 5
    group by p.id, p.score
    order by p.score desc, p.id
    fetch first 100 rows only) x
  into :a0, :a1, :a2, :a3;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100 and u.rep > 5 and rand() >= 0
    group by p.id, p.score
    order by p.score desc, p.id
    fetch first 100 rows only) x
  into :b0, :b1, :b2, :b3;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1)) then
    exception e_diff 'R6: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'R6', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100 and u.rep > 5
    group by p.id, p.score
    order by p.score desc, p.id
    fetch first 100 rows only) x;
-- R7
set explain on;
set planonly on;
select distinct p.score k, count(c.id) a1
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 900
    group by p.id, p.score
    order by p.score desc, count(c.id)
    fetch first 100 rows only;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision;
  declare b0 double precision; declare b1 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0)
  from (select distinct p.score k, count(c.id) a1
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 900
    group by p.id, p.score
    order by p.score desc, count(c.id)
    fetch first 100 rows only) x
  into :a0, :a1;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0)
  from (select distinct p.score k, count(c.id) a1
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 900 and rand() >= 0
    group by p.id, p.score
    order by p.score desc, count(c.id)
    fetch first 100 rows only) x
  into :b0, :b1;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1)) then
    exception e_diff 'R7: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1;
end^
set term ;^
select 'R7', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0)
  from (select distinct p.score k, count(c.id) a1
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 900
    group by p.id, p.score
    order by p.score desc, count(c.id)
    fetch first 100 rows only) x;
-- R8
set explain on;
set planonly on;
select pp.a k, count(cc.id) a1, sum(cc.val) a2, count(*) a3
    from pp left join cc on cc.a = pp.a and cc.b = pp.b
    group by pp.a
    order by pp.a desc
    fetch first 20 rows only;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select pp.a k, count(cc.id) a1, sum(cc.val) a2, count(*) a3
    from pp left join cc on cc.a = pp.a and cc.b = pp.b
    group by pp.a
    order by pp.a desc
    fetch first 20 rows only) x
  into :a0, :a1, :a2, :a3;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select pp.a k, count(cc.id) a1, sum(cc.val) a2, count(*) a3
    from pp left join cc on cc.a = pp.a and cc.b = pp.b
    where rand() >= 0
    group by pp.a
    order by pp.a desc
    fetch first 20 rows only) x
  into :b0, :b1, :b2, :b3;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1)) then
    exception e_diff 'R8: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'R8', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select pp.a k, count(cc.id) a1, sum(cc.val) a2, count(*) a3
    from pp left join cc on cc.a = pp.a and cc.b = pp.b
    group by pp.a
    order by pp.a desc
    fetch first 20 rows only) x;
commit;
drop database;

create database 'tstrv15n' user SYSDBA default character set utf8;
create exception e_diff 'the result differs';
create table u (id int not null, name varchar(40), rep int);
create table p (id int not null, owner int, score int, kind int, grp int, views int);
create table c (id int not null, pid int, flag int, val int);
create table v (id int not null, pid int, kind int, amount double precision);
create table b (id int not null, uid int);
create table h (id int not null, pid int, dt timestamp);
create table pp (a int not null, b int not null, score int);
create table cc (id int not null, a int, b int, val int);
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
    -- every 9th post has no owner, every 11th owner is not a user, every 13th post has no views
    insert into p values (:i, iif(mod(:i, 9) = 0, null, iif(mod(:i, 11) = 0, 5000 + :i, mod(:i * 13, 900) + 1)),
      mod(:i * 31, 1000), mod(:i, 5) + 1, mod(:i, 37), iif(mod(:i, 13) = 0, null, mod(:i * 97, 5000)));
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
  -- the table with the primary key of two columns: 3000 rows, 0..3 children each
  i = 1;
  n = 0;
  while (i <= 3000) do begin
    insert into pp values (mod(:i, 60), :i / 60, mod(:i * 31, 500));
    j = 0;
    while (j < mod(:i * 5, 4)) do begin
      n = n + 1;
      insert into cc values (:n, mod(:i, 60), :i / 60, mod(:n * 17, 100));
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
alter table pp add constraint pk_pp primary key (a, b);
alter table cc add constraint pk_cc primary key (id);
create index c_pid on c (pid);
create index v_pid on v (pid);
create index b_uid on b (uid);
create index h_pid on h (pid);
create index cc_ab on cc (a, b);
commit;
-- G1
set explain on;
set planonly on;
select p.id || '|' || coalesce(u.name, '~') k, count(c.id) a1, avg(v.amount) a2, count(v.id) a3, max(p.score) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid and v.kind = 8
    where p.score >= 100
    group by p.id, p.score, p.views, u.name
    order by p.views desc nulls first, p.id
    fetch first 100 rows only;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select p.id || '|' || coalesce(u.name, '~') k, count(c.id) a1, avg(v.amount) a2, count(v.id) a3, max(p.score) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid and v.kind = 8
    where p.score >= 100
    group by p.id, p.score, p.views, u.name
    order by p.views desc nulls first, p.id
    fetch first 100 rows only) x
  into :a0, :a1, :a2, :a3, :a4;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select p.id || '|' || coalesce(u.name, '~') k, count(c.id) a1, avg(v.amount) a2, count(v.id) a3, max(p.score) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid and v.kind = 8
    where p.score >= 100 and rand() >= 0
    group by p.id, p.score, p.views, u.name
    order by p.views desc nulls first, p.id
    fetch first 100 rows only) x
  into :b0, :b1, :b2, :b3, :b4;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1)) then
    exception e_diff 'G1: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'G1', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select p.id || '|' || coalesce(u.name, '~') k, count(c.id) a1, avg(v.amount) a2, count(v.id) a3, max(p.score) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid and v.kind = 8
    where p.score >= 100
    group by p.id, p.score, p.views, u.name
    order by p.views desc nulls first, p.id
    fetch first 100 rows only) x;
-- G2
set explain on;
set planonly on;
select p.id || '|' || coalesce(u.name, '~') k, count(c.id) a1, count(v.id) a2, count(b.id) a3, max(datediff(minute from timestamp '2024-01-01 00:00:00' to h.dt)) a4, max(p.score) a5
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid left join b on u.id = b.uid left join h on p.id = h.pid
    where p.score >= 300
    group by p.id, p.score, p.views, u.name
    order by p.score desc nulls first, p.views desc nulls first, p.id desc
    fetch first 50 rows only;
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
    group by p.id, p.score, p.views, u.name
    order by p.score desc nulls first, p.views desc nulls first, p.id desc
    fetch first 50 rows only) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.id || '|' || coalesce(u.name, '~') k, count(c.id) a1, count(v.id) a2, count(b.id) a3, max(datediff(minute from timestamp '2024-01-01 00:00:00' to h.dt)) a4, max(p.score) a5
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid left join b on u.id = b.uid left join h on p.id = h.pid
    where p.score >= 300 and rand() >= 0
    group by p.id, p.score, p.views, u.name
    order by p.score desc nulls first, p.views desc nulls first, p.id desc
    fetch first 50 rows only) x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1) or abs(a5 - b5) > 1e-9 * maxvalue(abs(a5), 1)) then
    exception e_diff 'G2: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'G2', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.id || '|' || coalesce(u.name, '~') k, count(c.id) a1, count(v.id) a2, count(b.id) a3, max(datediff(minute from timestamp '2024-01-01 00:00:00' to h.dt)) a4, max(p.score) a5
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid left join b on u.id = b.uid left join h on p.id = h.pid
    where p.score >= 300
    group by p.id, p.score, p.views, u.name
    order by p.score desc nulls first, p.views desc nulls first, p.id desc
    fetch first 50 rows only) x;
-- G3
set explain on;
set planonly on;
select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3, sum(v.amount) a4, count(*) a5
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.kind <> 3
    group by p.id, p.score
    order by p.score desc, p.id
    offset 30 rows fetch next 20 rows only;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision; declare a5 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision; declare b5 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3, sum(v.amount) a4, count(*) a5
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.kind <> 3
    group by p.id, p.score
    order by p.score desc, p.id
    offset 30 rows fetch next 20 rows only) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3, sum(v.amount) a4, count(*) a5
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.kind <> 3 and rand() >= 0
    group by p.id, p.score
    order by p.score desc, p.id
    offset 30 rows fetch next 20 rows only) x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1) or abs(a5 - b5) > 1e-9 * maxvalue(abs(a5), 1)) then
    exception e_diff 'G3: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'G3', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a5, 0)), 0)
  from (select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3, sum(v.amount) a4, count(*) a5
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.kind <> 3
    group by p.id, p.score
    order by p.score desc, p.id
    offset 30 rows fetch next 20 rows only) x;
-- G4
set explain on;
set planonly on;
select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3, count(*) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    group by p.id
    order by p.id desc
    fetch first 25 rows only;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3, count(*) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    group by p.id
    order by p.id desc
    fetch first 25 rows only) x
  into :a0, :a1, :a2, :a3, :a4;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3, count(*) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where rand() >= 0
    group by p.id
    order by p.id desc
    fetch first 25 rows only) x
  into :b0, :b1, :b2, :b3, :b4;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1)) then
    exception e_diff 'G4: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'G4', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3, count(*) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    group by p.id
    order by p.id desc
    fetch first 25 rows only) x;
-- G5
set explain on;
set planonly on;
select p.id k, max(p.score) a1, max(p.kind) a2
    from p left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 990
    group by p.id, p.score, c.flag
    order by p.score desc, p.id
    fetch first 120 rows only;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0)
  from (select p.id k, max(p.score) a1, max(p.kind) a2
    from p left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 990
    group by p.id, p.score, c.flag
    order by p.score desc, p.id
    fetch first 120 rows only) x
  into :a0, :a1, :a2;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0)
  from (select p.id k, max(p.score) a1, max(p.kind) a2
    from p left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 990 and rand() >= 0
    group by p.id, p.score, c.flag
    order by p.score desc, p.id
    fetch first 120 rows only) x
  into :b0, :b1, :b2;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1)) then
    exception e_diff 'G5: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2;
end^
set term ;^
select 'G5', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0)
  from (select p.id k, max(p.score) a1, max(p.kind) a2
    from p left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 990
    group by p.id, p.score, c.flag
    order by p.score desc, p.id
    fetch first 120 rows only) x;
-- G6
set explain on;
set planonly on;
select pp.a || '|' || pp.b k, count(cc.id) a1, sum(cc.val) a2, max(pp.score) a3, count(*) a4
    from pp left join cc on cc.a = pp.a and cc.b = pp.b
    where pp.score < 400
    group by pp.a, pp.b, pp.score
    order by pp.score desc, pp.b, pp.a
    fetch first 40 rows only;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select pp.a || '|' || pp.b k, count(cc.id) a1, sum(cc.val) a2, max(pp.score) a3, count(*) a4
    from pp left join cc on cc.a = pp.a and cc.b = pp.b
    where pp.score < 400
    group by pp.a, pp.b, pp.score
    order by pp.score desc, pp.b, pp.a
    fetch first 40 rows only) x
  into :a0, :a1, :a2, :a3, :a4;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select pp.a || '|' || pp.b k, count(cc.id) a1, sum(cc.val) a2, max(pp.score) a3, count(*) a4
    from pp left join cc on cc.a = pp.a and cc.b = pp.b
    where pp.score < 400 and rand() >= 0
    group by pp.a, pp.b, pp.score
    order by pp.score desc, pp.b, pp.a
    fetch first 40 rows only) x
  into :b0, :b1, :b2, :b3, :b4;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1)) then
    exception e_diff 'G6: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'G6', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select pp.a || '|' || pp.b k, count(cc.id) a1, sum(cc.val) a2, max(pp.score) a3, count(*) a4
    from pp left join cc on cc.a = pp.a and cc.b = pp.b
    where pp.score < 400
    group by pp.a, pp.b, pp.score
    order by pp.score desc, pp.b, pp.a
    fetch first 40 rows only) x;
-- G7
set explain on;
set planonly on;
select p.id k, count(d.id) a1, sum(d.val) a2, count(v.id) a3, count(*) a4
    from p left join (select c.id, c.pid, c.val from c where c.val > 10) d on d.pid = p.id left join v on v.pid = p.id
    where p.grp < 30
    group by p.id, p.views
    order by p.views desc nulls last, p.id
    fetch first 60 rows only;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select p.id k, count(d.id) a1, sum(d.val) a2, count(v.id) a3, count(*) a4
    from p left join (select c.id, c.pid, c.val from c where c.val > 10) d on d.pid = p.id left join v on v.pid = p.id
    where p.grp < 30
    group by p.id, p.views
    order by p.views desc nulls last, p.id
    fetch first 60 rows only) x
  into :a0, :a1, :a2, :a3, :a4;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select p.id k, count(d.id) a1, sum(d.val) a2, count(v.id) a3, count(*) a4
    from p left join (select c.id, c.pid, c.val from c where c.val > 10) d on d.pid = p.id left join v on v.pid = p.id
    where p.grp < 30 and rand() >= 0
    group by p.id, p.views
    order by p.views desc nulls last, p.id
    fetch first 60 rows only) x
  into :b0, :b1, :b2, :b3, :b4;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1)) then
    exception e_diff 'G7: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'G7', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select p.id k, count(d.id) a1, sum(d.val) a2, count(v.id) a3, count(*) a4
    from p left join (select c.id, c.pid, c.val from c where c.val > 10) d on d.pid = p.id left join v on v.pid = p.id
    where p.grp < 30
    group by p.id, p.views
    order by p.views desc nulls last, p.id
    fetch first 60 rows only) x;
-- G8
set explain on;
set planonly on;
select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3, sum(v.amount) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score between 200 and 800
    group by p.id, p.score
    order by p.score, p.id
    rows 5 to 24;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3, sum(v.amount) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score between 200 and 800
    group by p.id, p.score
    order by p.score, p.id
    rows 5 to 24) x
  into :a0, :a1, :a2, :a3, :a4;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3, sum(v.amount) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score between 200 and 800 and rand() >= 0
    group by p.id, p.score
    order by p.score, p.id
    rows 5 to 24) x
  into :b0, :b1, :b2, :b3, :b4;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1)) then
    exception e_diff 'G8: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'G8', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3, sum(v.amount) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score between 200 and 800
    group by p.id, p.score
    order by p.score, p.id
    rows 5 to 24) x;
-- G9
set explain on;
set planonly on;
select first 15 skip 7 p.id k, count(c.id) a1, min(c.val) a2, count(v.id) a3, max(v.amount) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    group by p.id, p.kind, p.views
    order by p.kind, p.views desc nulls last, p.id;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select first 15 skip 7 p.id k, count(c.id) a1, min(c.val) a2, count(v.id) a3, max(v.amount) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    group by p.id, p.kind, p.views
    order by p.kind, p.views desc nulls last, p.id) x
  into :a0, :a1, :a2, :a3, :a4;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select first 15 skip 7 p.id k, count(c.id) a1, min(c.val) a2, count(v.id) a3, max(v.amount) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where rand() >= 0
    group by p.id, p.kind, p.views
    order by p.kind, p.views desc nulls last, p.id) x
  into :b0, :b1, :b2, :b3, :b4;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1)) then
    exception e_diff 'G9: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'G9', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select first 15 skip 7 p.id k, count(c.id) a1, min(c.val) a2, count(v.id) a3, max(v.amount) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    group by p.id, p.kind, p.views
    order by p.kind, p.views desc nulls last, p.id) x;
-- G10
set explain on;
set planonly on;
select p.id k, count(distinct c.id) a1, count(distinct v.id) a2, max(p.score) a3
    from p left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100
    group by p.id, p.score
    order by p.score desc, p.id
    fetch first 30 rows only;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id k, count(distinct c.id) a1, count(distinct v.id) a2, max(p.score) a3
    from p left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100
    group by p.id, p.score
    order by p.score desc, p.id
    fetch first 30 rows only) x
  into :a0, :a1, :a2, :a3;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id k, count(distinct c.id) a1, count(distinct v.id) a2, max(p.score) a3
    from p left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100 and rand() >= 0
    group by p.id, p.score
    order by p.score desc, p.id
    fetch first 30 rows only) x
  into :b0, :b1, :b2, :b3;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1)) then
    exception e_diff 'G10: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'G10', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id k, count(distinct c.id) a1, count(distinct v.id) a2, max(p.score) a3
    from p left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100
    group by p.id, p.score
    order by p.score desc, p.id
    fetch first 30 rows only) x;
-- R1
set explain on;
set planonly on;
select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100
    group by p.id, p.score
    having count(c.id) > 2
    order by p.score desc, p.id
    fetch first 100 rows only;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100
    group by p.id, p.score
    having count(c.id) > 2
    order by p.score desc, p.id
    fetch first 100 rows only) x
  into :a0, :a1, :a2, :a3;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100 and rand() >= 0
    group by p.id, p.score
    having count(c.id) > 2
    order by p.score desc, p.id
    fetch first 100 rows only) x
  into :b0, :b1, :b2, :b3;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1)) then
    exception e_diff 'R1: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'R1', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100
    group by p.id, p.score
    having count(c.id) > 2
    order by p.score desc, p.id
    fetch first 100 rows only) x;
-- R2
set explain on;
set planonly on;
select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100
    group by p.id, p.score
    order by count(c.id) desc, p.id
    fetch first 100 rows only;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100
    group by p.id, p.score
    order by count(c.id) desc, p.id
    fetch first 100 rows only) x
  into :a0, :a1, :a2, :a3;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100 and rand() >= 0
    group by p.id, p.score
    order by count(c.id) desc, p.id
    fetch first 100 rows only) x
  into :b0, :b1, :b2, :b3;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1)) then
    exception e_diff 'R2: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'R2', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100
    group by p.id, p.score
    order by count(c.id) desc, p.id
    fetch first 100 rows only) x;
-- R3
set explain on;
set planonly on;
select p.id || '|' || coalesce(u.name, '~') k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100
    group by p.id, p.score, u.name
    order by u.name nulls last, p.id
    fetch first 100 rows only;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id || '|' || coalesce(u.name, '~') k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100
    group by p.id, p.score, u.name
    order by u.name nulls last, p.id
    fetch first 100 rows only) x
  into :a0, :a1, :a2, :a3;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id || '|' || coalesce(u.name, '~') k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100 and rand() >= 0
    group by p.id, p.score, u.name
    order by u.name nulls last, p.id
    fetch first 100 rows only) x
  into :b0, :b1, :b2, :b3;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1)) then
    exception e_diff 'R3: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'R3', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id || '|' || coalesce(u.name, '~') k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100
    group by p.id, p.score, u.name
    order by u.name nulls last, p.id
    fetch first 100 rows only) x;
-- R4
set explain on;
set planonly on;
select p.score k, count(c.id) a1, sum(c.val) a2, count(v.id) a3, count(*) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    group by p.score
    order by p.score desc
    fetch first 10 rows only;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision; declare a4 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision; declare b4 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select p.score k, count(c.id) a1, sum(c.val) a2, count(v.id) a3, count(*) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    group by p.score
    order by p.score desc
    fetch first 10 rows only) x
  into :a0, :a1, :a2, :a3, :a4;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select p.score k, count(c.id) a1, sum(c.val) a2, count(v.id) a3, count(*) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where rand() >= 0
    group by p.score
    order by p.score desc
    fetch first 10 rows only) x
  into :b0, :b1, :b2, :b3, :b4;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1) or abs(a4 - b4) > 1e-9 * maxvalue(abs(a4), 1)) then
    exception e_diff 'R4: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'R4', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a4, 0)), 0)
  from (select p.score k, count(c.id) a1, sum(c.val) a2, count(v.id) a3, count(*) a4
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    group by p.score
    order by p.score desc
    fetch first 10 rows only) x;
-- R5
set explain on;
set planonly on;
select p.id || '|' || u.name k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100
    group by p.id, p.score, u.name
    order by p.score desc, p.id
    fetch first 100 rows only;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id || '|' || u.name k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100
    group by p.id, p.score, u.name
    order by p.score desc, p.id
    fetch first 100 rows only) x
  into :a0, :a1, :a2, :a3;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id || '|' || u.name k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100 and rand() >= 0
    group by p.id, p.score, u.name
    order by p.score desc, p.id
    fetch first 100 rows only) x
  into :b0, :b1, :b2, :b3;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1)) then
    exception e_diff 'R5: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'R5', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id || '|' || u.name k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100
    group by p.id, p.score, u.name
    order by p.score desc, p.id
    fetch first 100 rows only) x;
-- R6
set explain on;
set planonly on;
select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100 and u.rep > 5
    group by p.id, p.score
    order by p.score desc, p.id
    fetch first 100 rows only;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100 and u.rep > 5
    group by p.id, p.score
    order by p.score desc, p.id
    fetch first 100 rows only) x
  into :a0, :a1, :a2, :a3;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100 and u.rep > 5 and rand() >= 0
    group by p.id, p.score
    order by p.score desc, p.id
    fetch first 100 rows only) x
  into :b0, :b1, :b2, :b3;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1)) then
    exception e_diff 'R6: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'R6', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select p.id k, count(c.id) a1, sum(c.val) a2, count(v.id) a3
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 100 and u.rep > 5
    group by p.id, p.score
    order by p.score desc, p.id
    fetch first 100 rows only) x;
-- R7
set explain on;
set planonly on;
select distinct p.score k, count(c.id) a1
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 900
    group by p.id, p.score
    order by p.score desc, count(c.id)
    fetch first 100 rows only;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision;
  declare b0 double precision; declare b1 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0)
  from (select distinct p.score k, count(c.id) a1
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 900
    group by p.id, p.score
    order by p.score desc, count(c.id)
    fetch first 100 rows only) x
  into :a0, :a1;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0)
  from (select distinct p.score k, count(c.id) a1
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 900 and rand() >= 0
    group by p.id, p.score
    order by p.score desc, count(c.id)
    fetch first 100 rows only) x
  into :b0, :b1;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1)) then
    exception e_diff 'R7: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1;
end^
set term ;^
select 'R7', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0)
  from (select distinct p.score k, count(c.id) a1
    from p left join u on p.owner = u.id left join c on p.id = c.pid left join v on p.id = v.pid
    where p.score >= 900
    group by p.id, p.score
    order by p.score desc, count(c.id)
    fetch first 100 rows only) x;
-- R8
set explain on;
set planonly on;
select pp.a k, count(cc.id) a1, sum(cc.val) a2, count(*) a3
    from pp left join cc on cc.a = pp.a and cc.b = pp.b
    group by pp.a
    order by pp.a desc
    fetch first 20 rows only;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 double precision; declare a1 double precision; declare a2 double precision; declare a3 double precision;
  declare b0 double precision; declare b1 double precision; declare b2 double precision; declare b3 double precision;
begin
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select pp.a k, count(cc.id) a1, sum(cc.val) a2, count(*) a3
    from pp left join cc on cc.a = pp.a and cc.b = pp.b
    group by pp.a
    order by pp.a desc
    fetch first 20 rows only) x
  into :a0, :a1, :a2, :a3;
  select count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select pp.a k, count(cc.id) a1, sum(cc.val) a2, count(*) a3
    from pp left join cc on cc.a = pp.a and cc.b = pp.b
    where rand() >= 0
    group by pp.a
    order by pp.a desc
    fetch first 20 rows only) x
  into :b0, :b1, :b2, :b3;
  if (abs(a0 - b0) > 1e-9 * maxvalue(abs(a0), 1) or abs(a1 - b1) > 1e-9 * maxvalue(abs(a1), 1) or abs(a2 - b2) > 1e-9 * maxvalue(abs(a2), 1) or abs(a3 - b3) > 1e-9 * maxvalue(abs(a3), 1)) then
    exception e_diff 'R8: ' || a0 || '/' || b0 || ' ' || a1 || '/' || b1 || ' ' || a2 || '/' || b2 || ' ' || a3 || '/' || b3;
end^
set term ;^
select 'R8', count(*), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a1, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a2, 0)), 0), coalesce(sum(cast(mod(hash(x.k), 1009) + 1 as double precision) * coalesce(x.a3, 0)), 0)
  from (select pp.a k, count(cc.id) a1, sum(cc.val) a2, count(*) a3
    from pp left join cc on cc.a = pp.a and cc.b = pp.b
    group by pp.a
    order by pp.a desc
    fetch first 20 rows only) x;
commit;
drop database;
