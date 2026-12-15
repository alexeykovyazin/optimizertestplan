-- Test 116: the price of the spill of the hash aggregation against the sort (the note 4.117).
--
--   select g, count(*), sum(val) from t group by g
--
-- The groups do not fit the memory of the hash table. The hash aggregation writes the rows of the
-- groups that are not in memory into partitions and reads every partition once. The partitions are
-- up to 64, so a row is written and read one time while the groups are not more than 64 times the
-- memory holds. The price counted one write and read per "pass" (the groups over the groups the
-- memory holds) and refused the method past 8 passes. The sort of the same input had no price for
-- its own runs in the temp space. So the plan kept "Sort + Aggregate" where the hash aggregation is
-- faster. Found on the SQLStorm queries after the note 4.114 (224 plans went back to the sort).
--
-- The alias "tstrv17" has ShowExplainCardinality = true, AggregateHashMemory = 2M and
-- TempCacheLimit = 4M: the hash table holds about 10 thousand groups.
-- T has 200000 rows. G and H have no index and no statistics: the price takes every row as a group
-- (about 20 passes). show116.py in results/agg_spill_price_1214 checks the method in the plan and
-- the result of every case.
--
-- The cases (the method of the build before the change is in brackets):
--   S1 - 100000 groups, 2 rows per group: "Hash Aggregate" (Sort + Aggregate);
--   S2 - 100 groups, they fit the memory: "Hash Aggregate" (the same, a control);
--   S3 - DISTINCT of 100000 values: "Hash Unique" (Unique Sort);
--   S4 - 200000 groups, every row is a group: "Hash Aggregate" (Sort + Aggregate).
-- The results: S1 100000, 200000, 97501390; S2 100, 200000, 97501390; S3 100000, 4999950000;
-- S4 200000, 200000, 97501390.
set bail on;
create database 'tstrv17' user SYSDBA default character set utf8;
create table t (id int not null primary key, g int, h int, k int, val int);
commit;
set term ^;
execute block as declare i int = 0; begin
  while (i < 200000) do begin
    insert into t values (:i, mod(:i, 100000), :i / 100000, mod(:i, 100), mod(:i, 977));
    i = i + 1;
  end
end^
set term ;^
commit;
create index t_k on t (k);
commit;

set explain on;
select 'S1' as tag, count(*), sum(n), sum(sv) from (select g, count(*) n, sum(val) sv from t group by g);
select 'S2' as tag, count(*), sum(n), sum(sv) from (select k, count(*) n, sum(val) sv from t group by k);
select 'S3' as tag, count(*), sum(g) from (select distinct g from t);
select 'S4' as tag, count(*), sum(n), sum(sv) from (select g, h, count(*) n, sum(val) sv from t group by g, h);
set explain off;
commit;
drop database;
