-- Test 100: a LEFT JOIN inside a lateral derived table, with an ON that refers to a stream of the parent query.
-- The optimizer note 4.76: a left join is lifted into the join order of its RSE, the condition of the join
-- is kept apart from the boolean and the relations of the RSE.
-- The defect (hqbird 80410e4b1a): the walks over the RSE (computable, findDependentFromStreams,
-- collectStreams) did not see the conditions kept apart. A lateral derived table whose only reference to the
-- parent query was in the ON of its left join was taken for an independent source: it was joined before the
-- parent stream, and the condition read a stream with no record - "no current record for fetch operation".
-- The alias "tstsqc" must have SubQueryConversion = true in databases.conf (the defect does not depend on it).
-- U has the rows 1 - 4 with J = 0, 1, 0, 1. A has 6 rows, B has 6 rows with the same keys, B.J = 0, 1, 2.
-- Expected: L01 4 24 8; L02 4 24 8; L03 4 24 12; L04 4 12 4; L05 4 8 (the rows of U: 4).
-- The build with the defect fails in L01, L02, L03 and L04.
set bail off;
set names utf8;
create database 'tstsqc' user SYSDBA default character set utf8;
create table u (id int not null primary key, j int);
create table a (id int not null primary key, k int);
create table b (id int not null primary key, k int, j int);
create table c (id int not null primary key);
commit;
insert into u values (1, 0);
insert into u values (2, 1);
insert into u values (3, 0);
insert into u values (4, 1);
insert into a values (1, 1);
insert into a values (2, 2);
insert into a values (3, 3);
insert into a values (4, 4);
insert into a values (5, 5);
insert into a values (6, 6);
insert into b select id, k, mod(id, 3) from a;
insert into c select id from a where id <= 3;
commit;
set list on;
-- the plain left join: every row of U gets 6 rows of A, 2 of them with a pair in B
select 'L01' q, count(*) c, sum(x.c1) s, sum(x.m1) m from u
  cross join lateral (select count(*) c1, count(b.id) m1 from a left join b on b.k = a.k and b.j = u.j) x;
-- an expression over the parent stream
select 'L02' q, count(*) c, sum(x.c1) s, sum(x.m1) m from u
  cross join lateral (select count(*) c1, count(b.id) m1 from a left join b on b.k = a.k and b.j - u.j = 0) x;
-- an inequality: B.J > U.J gives 4 pairs for J = 0 and 2 pairs for J = 1
select 'L03' q, count(*) c, sum(x.c1) s, sum(x.m1) m from u
  cross join lateral (select count(*) c1, count(b.id) m1 from a left join b on b.k = a.k and b.j > u.j) x;
-- an inner join after the left join
select 'L04' q, count(*) c, sum(x.c1) s, sum(x.m1) m from u
  cross join lateral (select count(*) c1, count(b.id) m1 from a left join b on b.k = a.k and b.j = u.j
    join c on c.id = a.id) x;
-- a scalar sub-query: it is evaluated for every row of U and was right before the fix too
select 'L05' q, count(*) c, sum((select count(b.id) from a left join b on b.k = a.k and b.j = u.j)) s from u;
commit;
drop database;
