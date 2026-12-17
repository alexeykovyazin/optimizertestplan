-- Test 124: a special join with a raised leading part - a table that takes the key of its index scan
-- from a river (the note 4.129).
--
-- Five small tables T1 - T5 (7 - 12 rows, with NULLs and with keys that have no pair), the data of the
-- test 123. The alias "tstrv25" has SubQueryConversion = true and SpecialJoinOrderByCost = true.
--
-- With SpecialJoinOrderByCost the leading part of a semi-join written with JOIN is raised into the RSE
-- of the semi-join. Its tables then stand next to the rivers of its table expressions (a left join, a
-- view, a derived table). P.F = X2.F and X2.F = X3.A give P.F = X3.A, so X3 reads the index T5_A by the
-- key P.F of the river. The raised RSE did not join such a table to its river by the nested loops: the
-- table became a river of its own and went under the record buffer of a hash join with the river of
-- the key. Every case S failed with "no current record for fetch operation" (SQLSTATE 22000).
--
-- Every case prints its tag, the COUNT of its query and the expected COUNT under the explained plan.
-- "set bail on" stops the test at the first error.
--   S1 - the query of the review: a left join, two tables, EXISTS: 18;
--   S2 - EXISTS on another column and another table: 15;
--   S3 - IN instead of EXISTS: 15;
--   S4 - a derived table with DISTINCT in the place of the left join: 16;
--   S5 - a view with a left join in the place of the left join: 9;
--   S6 - the joins written as a chain, without the nested ON: 18;
--   S7 - two EXISTS: 18;
--   S8 - the table in the middle is T3, the last table is read by its primary key: 4;
--   C1, C2 - controls, an expression in one of the equalities, no derived equality (they passed
--        before the fix): 18, 18;
--   C3 - a control, no river: a plain table in the place of the left join: 16;
--   C4 - a control, NOT EXISTS: the leading part of an anti-join is not raised: 6.
set bail on;
create database 'tstrv25' user SYSDBA;
create table t1 (id int not null primary key, a int, b int, f int);
create table t2 (id int not null primary key, a int, b int, f int);
create table t3 (id int not null primary key, a int, b int, f int);
create table t4 (id int not null primary key, a int, b int, f int);
create table t5 (id int not null primary key, a int, b int, f int);
commit;
insert into t1 values (1, 1, 2, 8);
insert into t1 values (2, null, 3, 1);
insert into t1 values (3, 2, null, 8);
insert into t1 values (4, 1, 1, 9);
insert into t1 values (5, 1, 2, 4);
insert into t1 values (6, 2, 1, 10);
insert into t1 values (7, 2, 1, null);
insert into t1 values (8, null, 2, 8);
insert into t1 values (9, 4, 2, 1);
insert into t1 values (10, null, null, 7);
insert into t1 values (11, 2, null, 2);
insert into t1 values (12, 4, 1, 4);
insert into t2 values (1, 2, 2, 6);
insert into t2 values (2, 5, 3, 10);
insert into t2 values (3, null, 2, 8);
insert into t2 values (4, 4, null, 10);
insert into t2 values (5, null, 1, 4);
insert into t2 values (6, null, 1, 3);
insert into t2 values (7, 2, 1, 9);
insert into t2 values (8, null, 2, 9);
insert into t2 values (9, 4, 1, 3);
insert into t2 values (10, null, 2, 2);
insert into t3 values (1, 2, 3, 9);
insert into t3 values (2, 3, 1, 5);
insert into t3 values (3, null, 3, 8);
insert into t3 values (4, null, 1, 7);
insert into t3 values (5, null, 1, 6);
insert into t3 values (6, 3, 3, 7);
insert into t3 values (7, 4, 1, 10);
insert into t3 values (8, 2, 1, 8);
insert into t3 values (9, 2, 1, 10);
insert into t4 values (1, 3, 2, 7);
insert into t4 values (2, null, 2, 4);
insert into t4 values (3, 4, 2, 11);
insert into t4 values (4, null, null, 6);
insert into t4 values (5, null, 1, 6);
insert into t4 values (6, null, 1, 5);
insert into t4 values (7, 3, 1, 1);
insert into t4 values (8, null, 3, null);
insert into t5 values (1, 5, 1, 5);
insert into t5 values (2, 4, 2, 3);
insert into t5 values (3, 1, null, 6);
insert into t5 values (4, 4, 1, 1);
insert into t5 values (5, 4, 1, 4);
insert into t5 values (6, 1, 3, 4);
insert into t5 values (7, 2, 2, 9);
commit;
create index t1_f on t1 (f);
create index t2_f on t2 (f);
create index t3_a on t3 (a);
create index t4_f on t4 (f);
create index t5_a on t5 (a);
create view v12 as select x.id, x.a, y.b, y.f from t1 x left join t2 y on y.f = x.id;
commit;
set heading off;
set explain on;
select 'S1', q.c, 18 from (select count(*) from (t1 p left join t2 q on q.f = p.id) join t5 x2 join t5 x3 on x2.f = x3.a on p.f = x2.f where exists (select 1 from t5 z where z.a = x3.a)) q (c);
select 'S2', q.c, 15 from (select count(*) from (t1 p left join t2 q on q.f = p.id) join t5 x2 join t5 x3 on x2.f = x3.a on p.f = x2.f where exists (select 1 from t4 z where z.b = x3.b)) q (c);
select 'S3', q.c, 15 from (select count(*) from (t1 p left join t2 q on q.f = p.id) join t5 x2 join t5 x3 on x2.f = x3.a on p.f = x2.f where x3.b in (select z.b from t4 z)) q (c);
select 'S4', q.c, 16 from (select count(*) from (select distinct p.f, p.id from t1 p) d join t5 x2 join t5 x3 on x2.f = x3.a on d.f = x2.f where exists (select 1 from t5 z where z.a = x3.a)) q (c);
select 'S5', q.c, 9 from (select count(*) from v12 d join t5 x2 join t5 x3 on x2.f = x3.a on d.id = x2.f where exists (select 1 from t5 z where z.a = x3.a)) q (c);
select 'S6', q.c, 18 from (select count(*) from (t1 p left join t2 q on q.f = p.id) join t5 x2 on p.f = x2.f join t5 x3 on x2.f = x3.a where exists (select 1 from t5 z where z.a = x3.a)) q (c);
select 'S7', q.c, 18 from (select count(*) from (t1 p left join t2 q on q.f = p.id) join t5 x2 join t5 x3 on x2.f = x3.a on p.f = x2.f where exists (select 1 from t5 z where z.a = x3.a) and exists (select 1 from t4 w where w.f = x2.id)) q (c);
select 'S8', q.c, 4 from (select count(*) from (t1 p left join t2 q on q.f = p.id) join t3 x2 join t5 x3 on x2.f = x3.id on p.f = x2.f where exists (select 1 from t5 z where z.a = x3.a)) q (c);
select 'C1', q.c, 18 from (select count(*) from (t1 p left join t2 q on q.f = p.id) join t5 x2 join t5 x3 on x2.f + 0 = x3.a on p.f = x2.f where exists (select 1 from t5 z where z.a = x3.a)) q (c);
select 'C2', q.c, 18 from (select count(*) from (t1 p left join t2 q on q.f = p.id) join t5 x2 join t5 x3 on x2.f = x3.a on p.f + 0 = x2.f where exists (select 1 from t5 z where z.a = x3.a)) q (c);
select 'C3', q.c, 16 from (select count(*) from t1 p join t5 x2 join t5 x3 on x2.f = x3.a on p.f = x2.f where exists (select 1 from t5 z where z.a = x3.a)) q (c);
select 'C4', q.c, 6 from (select count(*) from (t1 p left join t2 q on q.f = p.id) join t5 x2 join t5 x3 on x2.f = x3.a on p.f = x2.f where not exists (select 1 from t5 z where z.a = x3.b)) q (c);
set explain off;
commit;
