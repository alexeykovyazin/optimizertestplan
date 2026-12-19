-- Test 126: the estimate of a hash join by a unique output key when a river holds several streams
-- (the notes 4.137 and 4.139).
-- D is a derived table with GROUP BY A, B over RX (50 000 rows, 500 groups): the pair (A, B) is its unique
-- output key. RU has 10 000 rows, 20 rows for every pair (A, B). RT has 100 000 rows, 100 rows for every
-- value of GRP. RW2 has 20 000 rows, 2 rows for every RU.ID. The tables have no index on the join columns.
-- The rule of the unique output key gives the share 1 / MAX(the values of the key in D, the values of the
-- key columns in the other table).
-- P01: D is joined with RT first (500 x 100 = 50 000 rows), then the river (RT, D) is joined with RU by the
--   key of D. The join repeats every pair (A, B) 100 times, the pair still has 500 values.
--   Fact: 50 000 x 20 = 1 000 000 rows.
--   The defect (hqbird 4b1b793528): the rule took the rows of the river (50 000) as the count of the
--   values of the key: 50 000 x 10 000 / 50 000 = 10 000 rows, 100 times less than the fact.
--   Expected: the outer Hash Join has rows=1000000.00 (the rule takes the 500 rows of D).
-- P02: D is joined with the river (RW2, RU) by its key (the columns of RU) and by one more column
--   (D.M = W.M, a column of RW2). 1 of 10 rows passes D.M = W.M. Fact: 20 000 / 10 = 2 000 rows.
--   The defect: the rule priced the two key columns and lost D.M = W.M: 20 000 rows.
--   Expected: the outer Hash Join has rows=2000.00 (the share 1 / 10 by the 10 values of RW2.M).
-- P03, a control (the note 4.137): D is joined with the river (RW2, RU) by its key alone.
--   Fact: 20 000 rows. Expected: rows=20000.00, the same on the build with the defect.
-- Expected, E01: C = 1000000. E02: C = 2000. E03: C = 20000. The same on every build.
-- The alias "tstrv23" has ExtendedStatistics = true and ShowExplainCardinality = true.
set bail off;
set names utf8;
create database 'tstrv23' user SYSDBA default character set utf8;
create table rx (id integer not null, a integer, b integer, c integer);
create table ru (id integer not null primary key, a integer, b integer);
create table rt (grp integer, x integer);
create table rw2 (uid integer, m integer);
create index rw2_uid on rw2 (uid);
commit;
set term ^;
execute block as
  declare i integer = 0;
begin
  while (i < 100000) do
  begin
    if (i < 50000) then
      insert into rx (id, a, b, c) values (:i, mod(:i, 25), mod(:i / 25, 20), mod(:i, 1000));
    if (i < 10000) then
    begin
      insert into ru (id, a, b) values (:i, mod(:i, 25), mod(:i / 25, 20));
      insert into rw2 (uid, m) values (:i, mod(:i / 500, 10));
      insert into rw2 (uid, m) values (:i, mod(:i / 500 + 5, 10));
    end
    insert into rt (grp, x) values (mod(:i, 1000), :i);
    i = i + 1;
  end
end^
set term ;^
commit;
set statistics index rw2_uid;
alter database add extended statistics;
commit;
alter database refresh statistics;
commit;
set explain on;
set planonly;
-- P01
select count(*)
from rt t, (select a, b, max(c) c from rx group by a, b) d, ru u
where t.grp = d.c and u.a = d.a and u.b = d.b;
-- P02
select count(*)
from (select a, b, max(mod(c, 10)) m from rx group by a, b) d, ru u, rw2 w
where w.uid = u.id and d.a = u.a and d.b = u.b and d.m = w.m;
-- P03
select count(*)
from (select a, b, max(c) c from rx group by a, b) d, ru u, rw2 w
where w.uid = u.id and d.a = u.a and d.b = u.b;
set planonly off;
set explain off;
set list on;
select 'E01' q, count(*) c
from rt t, (select a, b, max(c) c from rx group by a, b) d, ru u
where t.grp = d.c and u.a = d.a and u.b = d.b;
select 'E02' q, count(*) c
from (select a, b, max(mod(c, 10)) m from rx group by a, b) d, ru u, rw2 w
where w.uid = u.id and d.a = u.a and d.b = u.b and d.m = w.m;
select 'E03' q, count(*) c
from (select a, b, max(c) c from rx group by a, b) d, ru u, rw2 w
where w.uid = u.id and d.a = u.a and d.b = u.b;
commit;
drop database;
