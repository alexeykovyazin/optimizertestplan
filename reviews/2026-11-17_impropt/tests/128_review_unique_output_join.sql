-- Test 128: the review of the note 4.149 (REVIEW-commits-2026-12-21.md), the fixes of the note 4.151.
-- IN over a grouped or DISTINCT sub-query becomes a plain join when the output of the sub-query has one row per
-- value of the key. Cases C and X count the rows of the outer table; every expected number is the result of the
-- sub-query execution (SubQueryConversion = false).
-- O has 6 rows, A = 1..6. T.X = 1, 1, 2, 2, 3, 6; T.V = '1', '01', '2', '2', '3', '6'; T.S = 'a', 'A', 'b', 'b',
-- 'c', 'f' (case-sensitive), O.S = 'a'..'f' (UNICODE_CI).
-- C01 (defect 1): IN (COUNT(X) GROUP BY X). COUNT(X) was taken as the key X. Expected 2; the defect 4.
-- C02: IN (SUM(X) GROUP BY X). Expected 4.
-- C03, C04 (defect 2): an INTEGER IN a VARCHAR grouped / DISTINCT: '1' and '01' are both equal to 1.
--   Expected 4; the defect 5.
-- C05 (defect 2): a case-insensitive column IN a case-sensitive DISTINCT. Expected 4; the defect 5.
-- C06 (defect 1): IN (COUNT(DISTINCT X) GROUP BY X). Expected 1; the defect 4.
-- C07: a DATE IN a DISTINCT TIMESTAMP. Expected 3. C08: the plain key, the control. Expected 4.
-- C09: IN (MAX(X) GROUP BY X), MAX of the key is the key. Expected 4.
-- C10: trailing blanks: 'a' and 'a ' are one group and equal. Expected 1.
-- C11: a BIGINT IN a grouped INTEGER, C12: a NUMERIC(9,2) IN a DISTINCT INTEGER. Expected 4 and 4.
-- C13: the key of a derived aggregate (a VARCHAR group) IN a DISTINCT INTEGER. Expected 5.
-- C14 (defect 2): an INTEGER IN a DISTINCT over a derived aggregate, its column is a VARCHAR group. The type is
--   found through the aggregate. Expected 4; the defect 5.
-- X01 (defect 3): EXISTS (SELECT DISTINCT K ... WHERE K = outer), K is case-insensitive, the outer column is
--   case-sensitive: the join read one arbitrary record of the group. Expected 1; the defect 0.
-- X02: the same, the other order of the rows. Expected 1.
-- X03 (defect 2): a BLOB IN a DISTINCT of BLOBs with the same contents. Expected 1; the defect 2.
-- J01 - J04: the conversion still works. The plans of the forms of the note 4.149 have a plain join - the word
--   "(semi)" is absent: GROUP BY, DISTINCT, GROUP BY + HAVING, a BIGINT outer key.
-- J05 - J07: the refused forms have the semi-join: COUNT(X), the VARCHAR key, EXISTS with DISTINCT.
-- J08: the outer key and the DISTINCT column are the keys of derived aggregates (the form of SQLStorm 7707): a
--   plain join. J09: the outer column is a COUNT of a derived aggregate, its type is not followed: the semi-join.
-- H01 (defect 4): HAVING over an aggregate with a list in WHERE: 50 keys, every group passes. Fact 50 rows.
--   Expected: Filter rows about 50; the defect 1.00.
-- H02: the aggregate as one of the two relations of a join, the HAVING of the derived table. Fact 100 000 groups,
--   all pass. Expected: Filter rows about 100 000.
-- R01 (defect 5): two branches without a common condition: a window over 2 000 rows and an aggregate over the
--   join of 100 000 orders and 400 000 lines that leaves 20 rows. The key of the aggregate is also IN a grouped
--   sub-query, the conversion joins the sub-query to the branch of the aggregate. Expected: this branch is the
--   first input of the nested loop, it is computed once. The order of the text computes it for every row of the
--   window.
-- R02: the control, the aggregate is the first in the text. Expected: the same order.
-- R03: R01 without IN: no converted sub-query, the order of the text stays, the window is the first.
-- E01, E02, E03: the rows of R01, R02 and R03. Expected 200, 200 and 200.
-- Results (2026-12-22, Windows x64 Release, embedded):
--   case            expected   46a3ce5e9f (before)   v5.0-impr-opt-review17 (after)
--   C01, C06        2, 1       4, 4                  2, 1
--   C03, C04, C05   4, 4, 4    5, 5, 5               4, 4, 4
--   C14             4          5                     4
--   X01, X03        1, 1       0, 2                  1, 1
--   the other C, X  the same on both builds
--   J05, J06, J07, J09: (inner) before, (semi) after; J01 - J04, J08: (inner) on both builds
--   H01             50         1.00                  49.95
--   H02             100 000    99 900                99 900
--   R01             aggregate  the window first      the aggregate first
--   R02, R03: the order of the text on both builds
--   R01, the rows of the join with the sub-query (fact 20): 2 095 782 before, 20.96 after
-- The alias "tstrv27" has ExtendedStatistics, ShowExplainCardinality, SubQueryConversion and
-- TableExpressionJoinByCost = true.
set bail off;
set names utf8;
create database 'tstrv27' user SYSDBA default character set utf8;
create collation ucs for utf8 from unicode;
commit;
create table o (id integer, a integer, b bigint, n numeric(9,2), s varchar(10) character set utf8 collate unicode_ci, d date);
create table t (x integer, v varchar(10), s varchar(10) character set utf8, ts timestamp);
create table p (s varchar(10));
create table x_a (x varchar(10) character set utf8 collate ucs);
create table x_t (k varchar(10) character set utf8 collate unicode_ci);
create table x_ab (id integer, b blob sub_type text);
create table x_tb (b blob sub_type text);
create table hv (k integer, v integer);
create table orders (id integer not null primary key, status char(1));
create table lines (order_id integer, qty integer);
create table usr (id integer not null primary key, pts integer);
commit;
insert into o values (1, 1, 1, 1, 'a', date '2020-01-01');
insert into o values (2, 2, 2, 2, 'b', date '2020-01-02');
insert into o values (3, 3, 3, 3, 'c', date '2020-01-03');
insert into o values (4, 4, 4, 4, 'd', date '2020-01-04');
insert into o values (5, 5, 5, 5, 'e', date '2020-01-05');
insert into o values (6, 6, 6, 6, 'f', date '2020-01-06');
insert into t values (1, '1',  'a', timestamp '2020-01-01 10:00');
insert into t values (1, '01', 'A', timestamp '2020-01-01 11:00');
insert into t values (2, '2',  'b', timestamp '2020-01-02 00:00');
insert into t values (2, '2',  'b', timestamp '2020-01-02 00:00');
insert into t values (3, '3',  'c', timestamp '2020-01-03 00:00');
insert into t values (6, '6',  'f', timestamp '2020-01-06 00:00');
insert into p values ('a');
insert into x_a values ('a');
insert into x_t values ('A');
insert into x_t values ('a');
insert into x_ab values (1, 'abc');
insert into x_tb values ('abc');
insert into x_tb values ('abc');
commit;
set term ^;
execute block as declare i integer = 0; begin
  while (i < 100000) do begin
    insert into hv values (mod(:i, 1000), :i);
    insert into orders values (:i, iif(mod(:i, 5000) = 0, 'X', 'N'));
    insert into lines values (:i, 1); insert into lines values (:i, 2);
    insert into lines values (:i, 3); insert into lines values (:i, 4);
    if (i < 2000) then insert into usr values (:i, :i);
    i = i + 1;
  end
end^
set term ;^
commit;
create index lines_order on lines (order_id);
create index hv_k on hv (k);
commit;
alter database add extended statistics;
commit;
alter database refresh statistics full;
commit;
set list on;
select 'C01' q, count(*) n from o where o.a in (select count(t.x) from t group by t.x);
select 'C02' q, count(*) n from o where o.a in (select sum(t.x) from t group by t.x);
select 'C03' q, count(*) n from o where o.a in (select t.v from t group by t.v);
select 'C04' q, count(*) n from o where o.a in (select distinct t.v from t);
select 'C05' q, count(*) n from o where o.s in (select distinct t.s from t);
select 'C06' q, count(*) n from o where o.a in (select count(distinct t.x) from t group by t.x);
select 'C07' q, count(*) n from o where o.d in (select distinct t.ts from t);
select 'C08' q, count(*) n from o where o.a in (select t.x from t group by t.x);
select 'C09' q, count(*) n from o where o.a in (select max(t.x) from t group by t.x);
insert into p values ('a ');
select 'C10' q, count(*) n from p q where q.s in (select distinct p.s from p) and char_length(q.s) = 1;
select 'C11' q, count(*) n from o where o.b in (select t.x from t group by t.x);
select 'C12' q, count(*) n from o where o.n in (select distinct t.x from t);
select 'C13' q, count(*) n from (select t.v k, count(*) c from t group by t.v) g where g.k in (select distinct o.a from o);
select 'C14' q, count(*) n from o where o.a in (select distinct g.k from (select t.v k, count(*) c from t group by t.v) g);
select 'X01' q, count(*) n from x_a a where exists (select distinct t.k from x_t t where t.k = a.x);
delete from x_t;
insert into x_t values ('a');
insert into x_t values ('A');
commit;
select 'X02' q, count(*) n from x_a a where exists (select distinct t.k from x_t t where t.k = a.x);
select 'X03' q, count(*) n from x_ab a where a.b in (select distinct tb.b from x_tb tb);
select 'E01' q, count(*) n from
  (select u.id, row_number() over (order by u.pts desc) rn from usr u) w
  join (select o.id, count(l.qty) c from orders o join lines l on l.order_id = o.id where o.status = 'X' group by o.id having count(l.qty) > 2) g on 1 = 1
  where w.rn <= 10 and g.id in (select order_id from lines group by order_id having count(qty) > 1);
select 'E02' q, count(*) n from
  (select o.id, count(l.qty) c from orders o join lines l on l.order_id = o.id where o.status = 'X' group by o.id having count(l.qty) > 2) g
  join (select u.id, row_number() over (order by u.pts desc) rn from usr u) w on 1 = 1
  where w.rn <= 10 and g.id in (select order_id from lines group by order_id having count(qty) > 1);
select 'E03' q, count(*) n from
  (select u.id, row_number() over (order by u.pts desc) rn from usr u) w
  join (select o.id, count(l.qty) c from orders o join lines l on l.order_id = o.id where o.status = 'X' group by o.id having count(l.qty) > 2) g on 1 = 1
  where w.rn <= 10;
set list off;
set planonly on;
set explain on;
select 'J01', o.id from o where o.a in (select t.x from t group by t.x);
select 'J02', o.id from o where o.a in (select distinct t.x from t);
select 'J03', o.id from o where o.a in (select t.x from t group by t.x having count(*) > 1);
select 'J04', o.id from o where o.b in (select t.x from t group by t.x);
select 'J05', o.id from o where o.a in (select count(t.x) from t group by t.x);
select 'J06', o.id from o where o.a in (select t.v from t group by t.v);
select 'J07', a.x from x_a a where exists (select distinct t.k from x_t t where t.k = a.x);
select 'J08', g.k from (select o.a k, count(*) c from o group by o.a) g
  where g.k in (select distinct e.k from (select t.x k, count(*) c from t group by t.x) e where e.c > 1);
select 'J09', g.k from (select o.a k, count(*) c from o group by o.a) g where g.c in (select distinct t.x from t);
select 'H01', k, count(*) c from hv where k in (1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38,39,40,41,42,43,44,45,46,47,48,49,50) group by k having count(v) > 50;
select 'H02', o.id, d.c from orders o join (select order_id, count(qty) c from lines group by order_id) d on d.order_id = o.id where d.c > 2;
select 'R01', w.id, g.id from
  (select u.id, row_number() over (order by u.pts desc) rn from usr u) w
  join (select o.id, count(l.qty) c from orders o join lines l on l.order_id = o.id where o.status = 'X' group by o.id having count(l.qty) > 2) g on 1 = 1
  where w.rn <= 10 and g.id in (select order_id from lines group by order_id having count(qty) > 1);
select 'R02', w.id, g.id from
  (select o.id, count(l.qty) c from orders o join lines l on l.order_id = o.id where o.status = 'X' group by o.id having count(l.qty) > 2) g
  join (select u.id, row_number() over (order by u.pts desc) rn from usr u) w on 1 = 1
  where w.rn <= 10 and g.id in (select order_id from lines group by order_id having count(qty) > 1);
select 'R03', w.id, g.id from
  (select u.id, row_number() over (order by u.pts desc) rn from usr u) w
  join (select o.id, count(l.qty) c from orders o join lines l on l.order_id = o.id where o.status = 'X' group by o.id having count(l.qty) > 2) g on 1 = 1
  where w.rn <= 10;
set planonly off;
set explain off;
drop database;
