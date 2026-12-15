-- Test 118: the sort of the sorted aggregation over a raised semi-join carries every stream of
-- the leading part of the join (the note 4.116).
--
--   select o.id, o.d, sum(l.q) from o, l
--   where o.id in (select l2.oid from l l2 group by l2.oid having sum(l2.q) > 0) and o.id = l.oid
--   group by o.id, o.d
--
-- SubQueryConversion makes the IN subquery a semi-join, SpecialJoinOrderByCost raises it into the
-- join order: the RSE of the aggregation has the relations O, L and the subquery. When the choice
-- of the hash aggregation is put off and ends with the sort, the aggregation builds the sort itself.
-- It took the first relation only as "the outer side of the semi-join": the columns of L were not
-- in the sort record, and SUM(l.q) added the value of the last row read from L for every row.
-- Found on the query 18 of TPC-H: SUM(l_quantity) was 196.00 in every row.
--
-- O has 60000 rows, L has one row per row of O, Q is 1..50. The alias "tstrv19" has
-- SubQueryConversion = true, SpecialJoinOrderByCost = true, AggregateHashMemory = 64K and
-- TempCacheLimit = 128K: the groups do not fit the hash table by far, the plan is the sort.
-- show118.py in results/agg_wrong_results_1215 checks the result and prints the method.
--
-- The cases (the result of the build before the change is in brackets):
--   Q1 - the query above: 60000 groups, the sum of Q is 1530000 (a wrong sum);
--   Q2 - the same with MIN(l.q) and MAX(l.q): 1530000 and 1530000 (wrong sums);
--   Q3 - the same without the subquery: 60000, 1530000 (the same, a control).
set bail on;
create database 'tstrv19' user SYSDBA default character set utf8;
create table o (id int not null primary key, d int, price int);
create table l (id int not null primary key, oid int, q int);
commit;
set term ^;
execute block as declare i int = 0; begin
  while (i < 60000) do begin
    insert into o values (:i, mod(:i, 365), mod(:i * 7, 1000));
    insert into l values (:i, :i, mod(:i, 50) + 1);
    i = i + 1;
  end
end^
set term ;^
commit;
create index l_oid on l (oid);
commit;

set explain on;
select 'Q1' as tag, count(*), sum(sq) from (select o.id, o.d, sum(l.q) sq from o, l
  where o.id in (select l2.oid from l l2 group by l2.oid having sum(l2.q) > 0) and o.id = l.oid
  group by o.id, o.d);
select 'Q2' as tag, count(*), sum(mn), sum(mx) from (select o.id, o.d, min(l.q) mn, max(l.q) mx from o, l
  where o.id in (select l2.oid from l l2 group by l2.oid having sum(l2.q) > 0) and o.id = l.oid
  group by o.id, o.d);
select 'Q3' as tag, count(*), sum(sq) from (select o.id, o.d, sum(l.q) sq from o, l
  where o.id = l.oid group by o.id, o.d);
set explain off;
commit;
drop database;
