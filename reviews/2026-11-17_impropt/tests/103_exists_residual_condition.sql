-- Test 103: EXISTS, IN and NOT EXISTS with an equality and other conditions of the outer tables.
-- The optimizer note 4.84. With SubQueryConversion = true such a sub-query becomes a semi-join or an anti-join:
-- the equality is the key of the join, the other conditions ("<>", "<", BETWEEN, OR, IS NULL) are checked for
-- every pair of rows with equal keys. Before, only the equalities were taken out of the sub-query, and a
-- sub-query with any other reference to the outer tables stayed a sub-query.
-- The aliases: "tstsqc" (SubQueryConversion = true) and "tst2def" (the default settings: the sub-queries
-- stay sub-queries). Every alias gets a database of its own with the same data.
-- P has 500 rows, C and D have 800 rows each (D has no index by K, C has an index by K),
-- E is empty. K, J have NULLs.
-- Every query Jnn must return the same values as the query Snn.
-- Expected plans of Jnn (one PLAN line means a join, two or more mean a sub-query):
--   01-06, 08-10, 13, 17, 21, 22, 24, 26-30: a hash join with D (HASH (..., D NATURAL)), no sub-query;
--   07: a hash join, the condition of the outer table filters P; 23: a hash join with the empty E;
--   14, 15, 16, 31: nested loops through the primary key of C;
--   11 (IN: the inequality is inside the derived table of IN), 12 (NOT IN with nullable keys and a
--   correlation), 18 (no equality), 19 (a nested sub-query in the condition), 20 (RAND in the condition):
--   stay sub-queries.
-- 25: DELETE by the EXISTS of 01, then the count of the rows left.
set bail off;
set names utf8;
create database 'tstsqc' user SYSDBA default character set utf8;
create table p (id int not null primary key, k int, j int, x int);
create table c (id int not null primary key, k int, j int, x int);
create table d (id int not null primary key, k int, j int, x int);
create table e (id int not null primary key, k int, x int);
commit;
set term ^;
execute block as
  declare i int = 1;
  declare h int;
begin
  while (i <= 500) do
  begin
    h = mod(i * 7919 + 13, 100003);
    insert into p (id, k, j, x) values (:i,
      iif(mod(:i, 10) = 0, null, mod(:h, 60)),
      iif(mod(:i, 7) = 0, null, mod(:h, 5)),
      mod(:i, 4));
    i = i + 1;
  end
  i = 1;
  while (i <= 800) do
  begin
    h = mod(i * 104729 + 7, 100019);
    insert into c (id, k, j, x) values (:i,
      iif(mod(:i, 9) = 0, null, mod(:h, 40) * 2),
      iif(mod(:i, 5) = 0, null, mod(:h, 5)),
      mod(:h, 3));
    i = i + 1;
  end
end^
set term ;^
commit;
insert into d select * from c;
commit;
create index c_k on c (k);
commit;
select rdb$config_value from rdb$config where rdb$config_name = 'SubQueryConversion';
set list on;
set plan on;
-- J01: the form of DSB 094: an equality and an inequality
select 'J01' q, count(*) c, sum(p.id) s from p where exists (select 1 from d where d.k = p.k and d.x <> p.x);
-- J02: NOT EXISTS with the same conditions
select 'J02' q, count(*) c, sum(p.id) s from p where not exists (select 1 from d where d.k = p.k and d.x <> p.x);
-- J03: a comparison of columns with NULLs
select 'J03' q, count(*) c, sum(p.id) s from p where exists (select 1 from d where d.k = p.k and d.j < p.j);
-- J04: NOT EXISTS, a comparison of columns with NULLs
select 'J04' q, count(*) c, sum(p.id) s from p where not exists (select 1 from d where d.k = p.k and d.j < p.j);
-- J05: OR with IS NULL of the inner column
select 'J05' q, count(*) c, sum(p.id) s from p where exists (select 1 from d where d.k = p.k and (d.j <> p.j or d.j is null));
-- J06: NOT EXISTS, OR with IS NULL of the outer column
select 'J06' q, count(*) c, sum(p.id) s from p where not exists (select 1 from d where d.k = p.k and (d.j <> p.j or p.j is null));
-- J07: EXISTS, an inequality over the outer table only (it filters the outer table)
select 'J07' q, count(*) c, sum(p.id) s from p where exists (select 1 from d where d.k = p.k and p.x > 1);
-- J08: NOT EXISTS, an inequality over the outer table only (a part of the match)
select 'J08' q, count(*) c, sum(p.id) s from p where not exists (select 1 from d where d.k = p.k and p.x > 1);
-- J09: BETWEEN with the outer values
select 'J09' q, count(*) c, sum(p.id) s from p where exists (select 1 from d where d.k = p.k and d.x between p.x and p.x + 1);
-- J10: NOT EXISTS, an expression of both tables
select 'J10' q, count(*) c, sum(p.id) s from p where not exists (select 1 from d where d.k = p.k and d.id + p.id > 700);
-- J11: IN with a correlated inequality
select 'J11' q, count(*) c, sum(p.id) s from p where p.k in (select d.k from d where d.x <> p.x);
-- J12: NOT IN with a correlated inequality (stays a sub-query: the keys are nullable)
select 'J12' q, count(*) c, sum(p.id) s from p where p.k not in (select d.k from d where d.x <> p.x);
-- J13: EXISTS and NOT EXISTS together (DSB 094)
select 'J13' q, count(*) c, sum(p.id) s from p where exists (select 1 from d where d.k = p.k and d.x <> p.x)
  and not exists (select 1 from c where c.k = p.k and c.j = 2 and c.x <> p.x);
-- J14: nested loops through the primary key of the inner table
select 'J14' q, count(*) c, sum(p.id) s from p where p.id between 71 and 99
  and exists (select 1 from c where c.id = p.k and c.x <> p.x);
-- J15: NOT EXISTS, nested loops
select 'J15' q, count(*) c, sum(p.id) s from p where p.id between 71 and 99
  and not exists (select 1 from c where c.id = p.k and c.x <> p.x);
-- J16: NOT EXISTS, nested loops, an inequality over the outer table only
select 'J16' q, count(*) c, sum(p.id) s from p where p.id between 71 and 99
  and not exists (select 1 from c where c.id = p.k and p.x > 1);
-- J17: the key is IS NOT DISTINCT FROM (the NULL keys match)
select 'J17' q, count(*) c, sum(p.id) s from p where exists (select 1 from d where d.k is not distinct from p.k and d.x <> p.x);
-- J18: no equality (stays a sub-query)
select 'J18' q, count(*) c, sum(p.id) s from p where exists (select 1 from d where d.x < p.x - 2);
-- J19: a nested sub-query in the condition (stays a sub-query)
select 'J19' q, count(*) c, sum(p.id) s from p where exists (select 1 from d where d.k = p.k
  and d.x <> (select min(c.x) from c where c.k = p.j * 2));
-- J20: RAND in the condition (stays a sub-query)
select 'J20' q, count(*) c, sum(p.id) s from p where exists (select 1 from d where d.k = p.k
  and d.x <> p.x + cast(rand() * 0 as int));
-- J21: the outer part is a join, the inequality compares the inner table with its second table
select 'J21' q, count(*) c, sum(p.id) s from p join c on c.id = p.id
  where exists (select 1 from d where d.k = p.k and d.j <> c.j);
-- J22: GROUP BY above the semi-join (four rows)
select 'J22' q, p.x, count(*) c from p where exists (select 1 from d where d.k = p.k and d.x <> p.x)
  group by p.x order by p.x;
-- J23: NOT EXISTS, the inner table is empty
select 'J23' q, count(*) c, sum(p.id) s from p where not exists (select 1 from e where e.k = p.k and e.x <> p.x);
-- J24: the table joined to itself (DSB 094)
select 'J24' q, count(*) c, sum(d1.id) s from d d1 where exists (select 1 from d d2 where d1.k = d2.k and d1.x <> d2.x);
set plan off;
-- J25: DELETE by the EXISTS of 01
delete from p where exists (select 1 from d where d.k = p.k and d.x <> p.x);
select 'J25' q, count(*) c, sum(p.id) s from p;
rollback;
set plan on;
-- J26: two keys and an inequality
select 'J26' q, count(*) c, sum(p.id) s from p where exists (select 1 from d where d.k = p.k and d.j = p.j and d.x <> p.x);
-- J27: the inner side is a derived table with GROUP BY
select 'J27' q, count(*) c, sum(p.id) s from p where exists (select 1 from (select k, max(x) mx from d group by k) g
  where g.k = p.k and g.mx <> p.x);
-- J28: the search for duplicates: the table joined to itself, a comparison of RDB$DB_KEY
select 'J28' q, count(*) c, sum(d1.id) s from d d1 where exists (select 1 from d d2 where d2.k = d1.k
  and d2.rdb$db_key < d1.rdb$db_key);
-- J29: EXISTS, OR of two ANDs over both tables (the optimizer derives P.X IN (1, 3) from it)
select 'J29' q, count(*) c, sum(p.id) s from p where exists (select 1 from d where d.k = p.k
  and ((p.x = 1 and d.x = 2) or (p.x = 3 and d.x = 0)));
-- J30: NOT EXISTS, the same OR (the derived condition must not filter the outer table)
select 'J30' q, count(*) c, sum(p.id) s from p where not exists (select 1 from d where d.k = p.k
  and ((p.x = 1 and d.x = 2) or (p.x = 3 and d.x = 0)));
-- J31: NOT EXISTS, the same OR, nested loops
select 'J31' q, count(*) c, sum(p.id) s from p where p.id between 71 and 99
  and not exists (select 1 from c where c.id = p.k and ((p.x = 1 and c.x = 2) or (p.x = 3 and c.x = 0)));
set plan off;
rollback;
drop database;
create database 'tst2def' user SYSDBA default character set utf8;
create table p (id int not null primary key, k int, j int, x int);
create table c (id int not null primary key, k int, j int, x int);
create table d (id int not null primary key, k int, j int, x int);
create table e (id int not null primary key, k int, x int);
commit;
set term ^;
execute block as
  declare i int = 1;
  declare h int;
begin
  while (i <= 500) do
  begin
    h = mod(i * 7919 + 13, 100003);
    insert into p (id, k, j, x) values (:i,
      iif(mod(:i, 10) = 0, null, mod(:h, 60)),
      iif(mod(:i, 7) = 0, null, mod(:h, 5)),
      mod(:i, 4));
    i = i + 1;
  end
  i = 1;
  while (i <= 800) do
  begin
    h = mod(i * 104729 + 7, 100019);
    insert into c (id, k, j, x) values (:i,
      iif(mod(:i, 9) = 0, null, mod(:h, 40) * 2),
      iif(mod(:i, 5) = 0, null, mod(:h, 5)),
      mod(:h, 3));
    i = i + 1;
  end
end^
set term ;^
commit;
insert into d select * from c;
commit;
create index c_k on c (k);
commit;
select rdb$config_value from rdb$config where rdb$config_name = 'SubQueryConversion';
set list on;
set plan on;
-- S01: the form of DSB 094: an equality and an inequality
select 'S01' q, count(*) c, sum(p.id) s from p where exists (select 1 from d where d.k = p.k and d.x <> p.x);
-- S02: NOT EXISTS with the same conditions
select 'S02' q, count(*) c, sum(p.id) s from p where not exists (select 1 from d where d.k = p.k and d.x <> p.x);
-- S03: a comparison of columns with NULLs
select 'S03' q, count(*) c, sum(p.id) s from p where exists (select 1 from d where d.k = p.k and d.j < p.j);
-- S04: NOT EXISTS, a comparison of columns with NULLs
select 'S04' q, count(*) c, sum(p.id) s from p where not exists (select 1 from d where d.k = p.k and d.j < p.j);
-- S05: OR with IS NULL of the inner column
select 'S05' q, count(*) c, sum(p.id) s from p where exists (select 1 from d where d.k = p.k and (d.j <> p.j or d.j is null));
-- S06: NOT EXISTS, OR with IS NULL of the outer column
select 'S06' q, count(*) c, sum(p.id) s from p where not exists (select 1 from d where d.k = p.k and (d.j <> p.j or p.j is null));
-- S07: EXISTS, an inequality over the outer table only (it filters the outer table)
select 'S07' q, count(*) c, sum(p.id) s from p where exists (select 1 from d where d.k = p.k and p.x > 1);
-- S08: NOT EXISTS, an inequality over the outer table only (a part of the match)
select 'S08' q, count(*) c, sum(p.id) s from p where not exists (select 1 from d where d.k = p.k and p.x > 1);
-- S09: BETWEEN with the outer values
select 'S09' q, count(*) c, sum(p.id) s from p where exists (select 1 from d where d.k = p.k and d.x between p.x and p.x + 1);
-- S10: NOT EXISTS, an expression of both tables
select 'S10' q, count(*) c, sum(p.id) s from p where not exists (select 1 from d where d.k = p.k and d.id + p.id > 700);
-- S11: IN with a correlated inequality
select 'S11' q, count(*) c, sum(p.id) s from p where p.k in (select d.k from d where d.x <> p.x);
-- S12: NOT IN with a correlated inequality (stays a sub-query: the keys are nullable)
select 'S12' q, count(*) c, sum(p.id) s from p where p.k not in (select d.k from d where d.x <> p.x);
-- S13: EXISTS and NOT EXISTS together (DSB 094)
select 'S13' q, count(*) c, sum(p.id) s from p where exists (select 1 from d where d.k = p.k and d.x <> p.x)
  and not exists (select 1 from c where c.k = p.k and c.j = 2 and c.x <> p.x);
-- S14: nested loops through the primary key of the inner table
select 'S14' q, count(*) c, sum(p.id) s from p where p.id between 71 and 99
  and exists (select 1 from c where c.id = p.k and c.x <> p.x);
-- S15: NOT EXISTS, nested loops
select 'S15' q, count(*) c, sum(p.id) s from p where p.id between 71 and 99
  and not exists (select 1 from c where c.id = p.k and c.x <> p.x);
-- S16: NOT EXISTS, nested loops, an inequality over the outer table only
select 'S16' q, count(*) c, sum(p.id) s from p where p.id between 71 and 99
  and not exists (select 1 from c where c.id = p.k and p.x > 1);
-- S17: the key is IS NOT DISTINCT FROM (the NULL keys match)
select 'S17' q, count(*) c, sum(p.id) s from p where exists (select 1 from d where d.k is not distinct from p.k and d.x <> p.x);
-- S18: no equality (stays a sub-query)
select 'S18' q, count(*) c, sum(p.id) s from p where exists (select 1 from d where d.x < p.x - 2);
-- S19: a nested sub-query in the condition (stays a sub-query)
select 'S19' q, count(*) c, sum(p.id) s from p where exists (select 1 from d where d.k = p.k
  and d.x <> (select min(c.x) from c where c.k = p.j * 2));
-- S20: RAND in the condition (stays a sub-query)
select 'S20' q, count(*) c, sum(p.id) s from p where exists (select 1 from d where d.k = p.k
  and d.x <> p.x + cast(rand() * 0 as int));
-- S21: the outer part is a join, the inequality compares the inner table with its second table
select 'S21' q, count(*) c, sum(p.id) s from p join c on c.id = p.id
  where exists (select 1 from d where d.k = p.k and d.j <> c.j);
-- S22: GROUP BY above the semi-join (four rows)
select 'S22' q, p.x, count(*) c from p where exists (select 1 from d where d.k = p.k and d.x <> p.x)
  group by p.x order by p.x;
-- S23: NOT EXISTS, the inner table is empty
select 'S23' q, count(*) c, sum(p.id) s from p where not exists (select 1 from e where e.k = p.k and e.x <> p.x);
-- S24: the table joined to itself (DSB 094)
select 'S24' q, count(*) c, sum(d1.id) s from d d1 where exists (select 1 from d d2 where d1.k = d2.k and d1.x <> d2.x);
set plan off;
-- S25: DELETE by the EXISTS of 01
delete from p where exists (select 1 from d where d.k = p.k and d.x <> p.x);
select 'S25' q, count(*) c, sum(p.id) s from p;
rollback;
set plan on;
-- S26: two keys and an inequality
select 'S26' q, count(*) c, sum(p.id) s from p where exists (select 1 from d where d.k = p.k and d.j = p.j and d.x <> p.x);
-- S27: the inner side is a derived table with GROUP BY
select 'S27' q, count(*) c, sum(p.id) s from p where exists (select 1 from (select k, max(x) mx from d group by k) g
  where g.k = p.k and g.mx <> p.x);
-- S28: the search for duplicates: the table joined to itself, a comparison of RDB$DB_KEY
select 'S28' q, count(*) c, sum(d1.id) s from d d1 where exists (select 1 from d d2 where d2.k = d1.k
  and d2.rdb$db_key < d1.rdb$db_key);
-- S29: EXISTS, OR of two ANDs over both tables (the optimizer derives P.X IN (1, 3) from it)
select 'S29' q, count(*) c, sum(p.id) s from p where exists (select 1 from d where d.k = p.k
  and ((p.x = 1 and d.x = 2) or (p.x = 3 and d.x = 0)));
-- S30: NOT EXISTS, the same OR (the derived condition must not filter the outer table)
select 'S30' q, count(*) c, sum(p.id) s from p where not exists (select 1 from d where d.k = p.k
  and ((p.x = 1 and d.x = 2) or (p.x = 3 and d.x = 0)));
-- S31: NOT EXISTS, the same OR, nested loops
select 'S31' q, count(*) c, sum(p.id) s from p where p.id between 71 and 99
  and not exists (select 1 from c where c.id = p.k and ((p.x = 1 and c.x = 2) or (p.x = 3 and c.x = 0)));
set plan off;
rollback;
drop database;
