-- Test 120: the estimate of a join whose key has a literal condition, with the collected extended
-- statistics (the note 4.119).
--
--   select ... from p left join c on c.pid = p.id where p.id < 2000
--
-- P has 20000 rows, C has 100000 rows, five per row of P. The condition "p.id < 2000" is copied over
-- the equality of the keys to the other side ("c.pid < 2000"): both tables are read with it, 2000 rows
-- of P and 10000 rows of C. The two conditions keep the same key values. The estimate of the join
-- counted them as two independent restrictions: the selectivity of a pair of rows came from the
-- distinct key values of the whole tables (20000) while the join runs over 2000 of them. The estimate
-- was 2801 rows for the left join and 1001 for the inner join; the fact is 10000.
--
-- The alias "tstrv21" has ExtendedStatistics = true and ShowExplainCardinality = true.
-- Every case prints its tag and the fact (COUNT); the estimate is the "rows=" of the top join in the
-- explained plan above the result. show120.py in results/key_twin_estimate_1215 prints the tag, the
-- fact and the estimate, and fails when an estimate is not within 0.5 .. 2 of the fact.
--
-- The cases (the estimate of the build before the change is in brackets):
--   K1 - the left join, WHERE p.id < 2000: 10000 (2801);
--   K2 - the inner join, WHERE p.id < 2000: 10000 (1001);
--   K3 - the left join, WHERE p.id BETWEEN 5000 AND 5999: 5000 (1200);
--   K4 - the inner join, the condition is written for the other table, WHERE c.pid >= 18000: 10000;
--   K5 - the left join, WHERE p.id = 77: 5;
--   K6 - a control: the condition is in ON and over C only (ON ... AND c.pid < 2000). The rows of P
--        are not removed: 18000 rows without a match and 10000 matches, 28000;
--   K7 - a control: the condition is over another column of P (p.score < 10): 10000.
set bail on;
create database 'tstrv21' user SYSDBA default character set utf8;
create table p (id int not null primary key, owner int, score int);
create table c (id int not null primary key, pid int, flag int, val int);
commit;
set term ^;
execute block as declare i int = 0; begin
  while (i < 20000) do begin insert into p values (:i, mod(:i, 2000), mod(:i, 100)); i = i + 1; end
  i = 0;
  while (i < 100000) do begin
    insert into c values (:i, mod(:i, 20000), mod(:i / 20000, 2), mod(:i, 977));
    i = i + 1;
  end
end^
set term ;^
commit;
create index c_pid on c (pid);
commit;
alter database add extended statistics;
commit;
alter database refresh statistics;
commit;

set explain on;
select 'K1' as tag, count(*) from (select p.id, c.id cid from p left join c on c.pid = p.id where p.id < 2000);
select 'K2' as tag, count(*) from (select p.id, c.id cid from p join c on c.pid = p.id where p.id < 2000);
select 'K3' as tag, count(*) from (select p.id, c.id cid from p left join c on c.pid = p.id
  where p.id between 5000 and 5999);
select 'K4' as tag, count(*) from (select p.id, c.id cid from p join c on c.pid = p.id where c.pid >= 18000);
select 'K5' as tag, count(*) from (select p.id, c.id cid from p left join c on c.pid = p.id where p.id = 77);
select 'K6' as tag, count(*) from (select p.id, c.id cid from p left join c on c.pid = p.id and c.pid < 2000);
select 'K7' as tag, count(*) from (select p.id, c.id cid from p left join c on c.pid = p.id where p.score < 10);
set explain off;
commit;
drop database;
