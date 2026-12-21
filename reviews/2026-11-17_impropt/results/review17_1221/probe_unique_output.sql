-- review 17 probes: IN over a grouped / DISTINCT sub-query turned into a plain join (af826aa026)
set bail off;
set names utf8;
recreate table o (id integer, a integer, s varchar(10) character set utf8 collate unicode_ci, d date);
recreate table t (x integer, v varchar(10), s varchar(10) character set utf8, ts timestamp);
commit;
-- o: a = 1..6
insert into o values (1, 1, 'a', date '2020-01-01');
insert into o values (2, 2, 'b', date '2020-01-02');
insert into o values (3, 3, 'c', date '2020-01-03');
insert into o values (4, 4, 'd', date '2020-01-04');
insert into o values (5, 5, 'e', date '2020-01-05');
insert into o values (6, 6, 'f', date '2020-01-06');
-- t: x = 1 (2 rows), 2 (2 rows), 3 (1 row), 6 (1 row); v has '1' and '01'; s has 'a' and 'A'
insert into t values (1, '1',  'a', timestamp '2020-01-01 10:00');
insert into t values (1, '01', 'A', timestamp '2020-01-01 11:00');
insert into t values (2, '2',  'b', timestamp '2020-01-02 00:00');
insert into t values (2, '2',  'b', timestamp '2020-01-02 00:00');
insert into t values (3, '3',  'c', timestamp '2020-01-03 00:00');
insert into t values (6, '6',  'f', timestamp '2020-01-06 00:00');
commit;
set list on;
-- C01 COUNT(x) grouped by x: counts 2, 2, 1, 1 -> o rows with a in {1, 2}: 2 rows
select 'C01' q, count(*) n from o where o.a in (select count(t.x) from t group by t.x);
-- C02 SUM(x) grouped by x: sums 2, 4, 3, 6 -> a in {2, 3, 4, 6}: 4 rows
select 'C02' q, count(*) n from o where o.a in (select sum(t.x) from t group by t.x);
-- C03 integer = varchar grouped: groups '1', '01', '2', '3', '6' -> a in {1, 2, 3, 6}: 4 rows
select 'C03' q, count(*) n from o where o.a in (select t.v from t group by t.v);
-- C04 the same by DISTINCT
select 'C04' q, count(*) n from o where o.a in (select distinct t.v from t);
-- C05 unicode_ci outer, case-sensitive inner DISTINCT: inner 'a', 'A', 'b', 'c', 'f' -> o.s in {a, b, c, f}: 4 rows
select 'C05' q, count(*) n from o where o.s in (select distinct t.s from t);
-- C06 COUNT(DISTINCT x) grouped by x: all 1 -> a = 1: 1 row
select 'C06' q, count(*) n from o where o.a in (select count(distinct t.x) from t group by t.x);
-- C07 date outer, timestamp inner DISTINCT: no timestamp at midnight of 01-01, 01-02 00:00, 01-03 00:00, 01-06 00:00 -> 3 rows
select 'C07' q, count(*) n from o where o.d in (select distinct t.ts from t);
-- C08 control: the plain form, x grouped -> a in {1, 2, 3, 6}: 4 rows
select 'C08' q, count(*) n from o where o.a in (select t.x from t group by t.x);
-- C09 MAX(x) grouped by x -> 4 rows
select 'C09' q, count(*) n from o where o.a in (select max(t.x) from t group by t.x);
set list off;
set planonly on;
select count(*) from o where o.a in (select count(t.x) from t group by t.x);
select count(*) from o where o.a in (select t.v from t group by t.v);
select count(*) from o where o.s in (select distinct t.s from t);
