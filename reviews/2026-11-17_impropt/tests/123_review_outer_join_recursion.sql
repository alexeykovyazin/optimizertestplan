-- Test 123: the review of the note 4.126 (the condition of an inner join turns the left join below it
-- into an inner one) and the fixes of the note 4.127.
--
-- Five small tables T1 - T5 (7 - 12 rows, with NULLs and with keys that have no pair). The alias
-- "tstrv24" has no parameters, the alias "tstrv24te" has TableExpressionJoinByCost = true.
--
-- Every case prints its tag and the COUNT of its query under the explained plan. show123.py in
-- results/outer_join_recursion_review_1216 prints every case with the number of the outer joins of its
-- plan and fails when the COUNT or that number is wrong; for the cases J it counts the inner hash
-- joins too.
--
-- The rule of the note 4.126 (the number of the outer joins before 4.126 is in brackets):
--   R1 - two left joins, the WHERE rejects the NULLs of the last table: no outer join is left (1);
--   R2 - a left join under an inner join, the ON of the inner join rejects the NULLs of the left
--        join: no outer join (1);
--   R3 - three left joins under one WHERE: no outer join (2);
--   R4 - the ON of the inner join is tolerant to NULLs (COALESCE): the left join stays, 1;
--   R5 - a limit of a derived table stands between the left join and the ON: the left join stays, 1;
--   R6 - a FULL join under an inner join is not touched by the rule: 1 full join.
--
-- A limit between a left join and a WHERE above it (the item 1 of the note 4.127). The left join is
-- below FIRST, SKIP or ROWS of a derived table or a CTE, the WHERE of the query above rejects its
-- NULLs. The limit counts the rows of the left join, so the left join must stay (the COUNT of the
-- build before the fix is in brackets; the same error is in Firebird 5.0):
--   L1 - FIRST 5: 4 (5);                      L2 - SKIP 3: 7 (6);
--   L3 - ROWS 3 TO 8: 4 (6);                  L4 - a CTE with FIRST 5: 4 (5);
--   L5 - FIRST over a derived table of the left join: 4 (5);
--   L6 - an inner join over the left join below FIRST: 4 (5);
--   L7 - the derived table with FIRST is the outer side of one more left join: 4 (5);
--   L8 - a FULL join below FIRST 12, the WHERE rejects the NULLs of both its sides: 7 (10);
--   L9 - a control: the WHERE is below the limit, in the same query. The left join is converted,
--        no outer join, 5.
--
-- Two table expressions joined through a table (the item 3 of the note 4.127). A window RP, an
-- aggregate TU and the table U between them: U reads RP by its primary key, an equality joins U
-- with TU. The plan was a nested loop RP, TU, U - the aggregate was computed again for every row
-- of the window. Now TU is joined by a hash join after RP and U:
--   J1 - written with inner joins: 1 inner hash join (0 before the fix);
--   J2 - RP left join U, the rule of the note 4.126 makes it inner: 1 inner hash join, no outer
--        join (0 inner hash joins on the top of the branch; an outer join before 4.126);
--   J3 - a control: the key of TU is a sub-query, it can't be a key of the hash join of the two
--        rivers. The plan stays a nested loop: 0 inner hash joins.
--
-- A table expression and a view written after it (the item 2 of the note 4.127), the alias with
-- TableExpressionJoinByCost. The copy of the join condition got its pass1 before the view was
-- expanded, the server process stopped with an access violation in V1 - V6:
--   V1 - a derived table with DISTINCT joined to a view;   V2 - a derived table with GROUP BY;
--   V3 - a view with DISTINCT;   V4 - a view with GROUP BY;   V5 - a view with a left join;
--   V6 - two references to the view with a left join;
--   V7 - a control: the plain view is written first.
set bail on;
create database 'tstrv24' user SYSDBA;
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
create view w1 as select x.id, y.b from t1 x left join t2 y on y.f = x.id;
create view w4 as select id, a, b from t4;
create view w5 as select distinct x.id, x.a from t1 x;
create view w6 as select x.a, count(*) c from t1 x group by x.a;
commit;
set heading off;
set explain on;
select 'R1', q.c from (select count(*) from t1 x left join t2 y on y.f = x.id left join t3 z on z.b = y.b where z.id > 2) q (c);
select 'R2', q.c from (select count(*) from (t1 x left join t2 y on y.f = x.id) join t3 z on z.b = y.b) q (c);
select 'R3', q.c from (select count(*) from t1 x left join t2 y on y.f = x.id left join t3 z on z.b = y.b left join t4 w on w.f = z.id where w.a > 0) q (c);
select 'R4', q.c from (select count(*) from (t1 x left join t2 y on y.f = x.id) join t3 z on z.b = coalesce(y.b, 1)) q (c);
select 'R5', q.c from (select count(*) from (select first 5 x.id, y.b from t1 x left join t2 y on y.f = x.id order by 1, 2) d join t3 z on z.b = d.b) q (c);
select 'R6', q.c from (select count(*) from (t1 x full join t2 y on y.f = x.id) join t3 z on z.b = y.b) q (c);
select 'L1', q.c from (select count(*) from (select first 5 x.id, y.b from t1 x left join t2 y on y.f = x.id order by 1, 2) d where d.b > 0) q (c);
select 'L2', q.c from (select count(*) from (select skip 3 x.id, y.b from t1 x left join t2 y on y.f = x.id order by 1, 2) d where d.b > 0) q (c);
select 'L3', q.c from (select count(*) from (select x.id, y.b from t1 x left join t2 y on y.f = x.id order by 1, 2 rows 3 to 8) d where d.b > 0) q (c);
select 'L4', q.c from (with c as (select first 5 x.id, y.b from t1 x left join t2 y on y.f = x.id order by 1, 2) select count(*) from c where c.b > 0) q (c);
select 'L5', q.c from (select count(*) from (select first 5 d0.* from (select x.id, y.b from t1 x left join t2 y on y.f = x.id) d0 order by 1, 2) d where d.b > 0) q (c);
select 'L6', q.c from (select count(*) from (select first 5 x.id, y.b from (t1 x left join t2 y on y.f = x.id) join t3 q on q.id = x.id order by 1, 2) d where d.b > 0) q (c);
select 'L7', q.c from (select count(*) from (select first 5 x.id, y.b from t1 x left join t2 y on y.f = x.id order by 1, 2) d left join t3 z on z.id = d.id where d.b > 0) q (c);
select 'L8', q.c from (select count(*) from (select first 12 y.id, x.id xid from t1 x full join t2 y on y.f = x.id order by 1 nulls first, 2 nulls first) d where d.xid > 0 and d.id > 0) q (c);
select 'L9', q.c from (select count(*) from (select first 5 x.id, y.b from t1 x left join t2 y on y.f = x.id where y.b > 0 order by 1, 2) d) q (c);
select 'J1', q.c from (select count(*) from (select x.id, row_number() over (order by x.id) rn from t1 x) rp join t2 u on u.id = rp.id join (select z.b, count(*) c from t3 z group by z.b) tu on tu.b = u.b) q (c);
select 'J2', q.c from (select count(*) from (select x.id, row_number() over (order by x.id) rn from t1 x) rp left join t2 u on u.id = rp.id join (select z.b, count(*) c from t3 z group by z.b) tu on tu.b = u.b) q (c);
select 'J3', q.c from (select count(*) from (select x.id, row_number() over (order by x.id) rn from t1 x) rp join t2 u on u.id = rp.id join (select z.b, count(*) c from t3 z group by z.b) tu on tu.b = (select max(q.b) from t4 q where q.id = u.id)) q (c);
set explain off;
commit;
create database 'tstrv24te' user SYSDBA;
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
create view w1 as select x.id, y.b from t1 x left join t2 y on y.f = x.id;
create view w4 as select id, a, b from t4;
create view w5 as select distinct x.id, x.a from t1 x;
create view w6 as select x.a, count(*) c from t1 x group by x.a;
commit;
set heading off;
set explain on;
select 'V1', q.c from (select count(*) from (select distinct x.id, y.b from t1 x left join t2 y on y.f = x.id) d join w4 v on d.id = v.b) q (c);
select 'V2', q.c from (select count(*) from (select x.id, count(*) c from t1 x group by x.id) d join w4 v on d.id = v.b) q (c);
select 'V3', q.c from (select count(*) from w5 d join w4 v on d.id = v.b) q (c);
select 'V4', q.c from (select count(*) from w6 d join w4 v on d.a = v.b) q (c);
select 'V5', q.c from (select count(*) from w1 d join w4 v on d.id = v.b) q (c);
select 'V6', q.c from (select count(*) from w1 d join w1 v on d.id = v.b) q (c);
select 'V7', q.c from (select count(*) from w4 v join w1 d on d.id = v.b) q (c);
set explain off;
