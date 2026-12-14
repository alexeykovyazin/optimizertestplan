-- Test 115: the estimate of the rows of a left join by the index of the join key (the note 4.114).
--
--   select ... from p left join c on c.pid = p.id
--
-- A row of P has five rows of C. The left join gives 100000 rows. The index of C.PID tells the number
-- of the rows of C per key. The estimate of "Hash Join (outer)" did not use it: it was the number of
-- the rows of P (20000). A chain of such joins kept this number, and the nodes above the chain (the
-- aggregation, the sort) were planned for a small input. Found on the SQLStorm query 11954.
--
-- The alias "tstrv16" has ShowExplainCardinality = true and no extended statistics.
-- Every case prints its tag and the fact (COUNT); the estimate is the "rows=" of the top join in the
-- explained plan above the result. show115.py in results/outer_join_estimate_1214 prints the tag, the
-- fact and the estimate, and fails when an estimate of a checked case is not within 0.5 .. 2 of the fact.
--
-- The checked cases (the estimate of the build before the change is in brackets):
--   E1 - one left join, 5 rows per key: 100000 (20000);
--   E2 - a chain of two left joins, 5 and 3 rows per key: 300000 (20000);
--   E3 - a range condition on the null-supplying table in ON: 3 of 5 rows pass it, 60000 (20000);
--   E4 - the left join by the primary key of the null-supplying table: 20000 (20000, a control);
--   E6 - WHERE leaves 2000 rows of P by its primary key: 10000 (2000);
--   E7 - the null-supplying side is a join of two tables, joined by nested loops: 60000 (a control,
--        the nested loops used the index before the change too).
-- Not checked, printed for the reader:
--   E5 - no index on the join key of the null-supplying table: the estimate has no source, it stays
--        the number of the rows of P (the fact is 40000).
-- The aggregation over the chain:
--   A1 - COUNT(c.id), COUNT(v.id) by the key of P: both sides are counted (the note 4.112) and pass one
--        row per row of P. The hash aggregation must stay in the plan: its input is priced by the rows
--        that reach it (20000), not by the rows of the joins (300000). Both sums must be 300000;
--   A2 - MAX(c.val) by P.ID and C.FLAG: the side is not counted, the aggregation reads every joined row.
-- The join above a counted side:
--   F1 - P joined to U, then the two left joins of A1, with conditions on P. The counted side of C
--        passes one row per row of P, so the join of V is priced by the rows of P, not by the rows
--        of the join of C (5 times more): V is read by the index V_PID in nested loops, not as a
--        whole into a hash table. The result must be 5000, 75000, 75000.
set bail on;
create database 'tstrv16' user SYSDBA default character set utf8;
create table u (id int not null primary key, name varchar(20));
create table p (id int not null primary key, owner int, score int);
create table c (id int not null primary key, pid int, flag int, val int);
create table v (id int not null primary key, pid int, amount int);
create table h (id int not null primary key, pid int);
commit;
set term ^;
execute block as declare i int = 0; begin
  while (i < 2000) do begin insert into u values (:i, 'u' || :i); i = i + 1; end
  i = 0;
  while (i < 20000) do begin insert into p values (:i, mod(:i, 2000), mod(:i, 100)); i = i + 1; end
  i = 0;
  while (i < 100000) do begin
    insert into c values (:i, mod(:i, 20000), mod(:i / 20000, 2), mod(:i, 977));
    if (i < 60000) then insert into v values (:i, mod(:i, 20000), mod(:i, 13));
    if (i < 40000) then insert into h values (:i, mod(:i, 20000));
    i = i + 1;
  end
end^
set term ;^
commit;
create index c_pid on c (pid);
create index v_pid on v (pid);
commit;

set explain on;
select 'E1' as tag, count(*) from (select p.id, c.id cid from p left join c on c.pid = p.id);
select 'E2' as tag, count(*) from (select p.id, c.id cid, v.id vid from p left join c on c.pid = p.id
  left join v on v.pid = p.id);
select 'E3' as tag, count(*) from (select p.id, c.id cid from p left join c on c.pid = p.id and c.flag < 1);
select 'E4' as tag, count(*) from (select p.id, u.name from p left join u on u.id = p.owner);
select 'E5' as tag, count(*) from (select p.id, h.id hid from p left join h on h.pid = p.id);
select 'E6' as tag, count(*) from (select p.id, c.id cid from p left join c on c.pid = p.id where p.id < 2000);
select 'E7' as tag, count(*) from (select p.id, c.id cid, v.amount from p
  left join (c join v on v.id = c.id) on c.pid = p.id);
select 'A1' as tag, count(*), sum(nc), sum(nv) from (select p.id, count(c.id) nc, count(v.id) nv
  from p left join c on c.pid = p.id left join v on v.pid = p.id group by p.id);
select 'A2' as tag, count(*), sum(mv) from (select p.id, c.flag, max(c.val) mv
  from p left join c on c.pid = p.id group by p.id, c.flag);
select 'F1' as tag, count(*), sum(nc), sum(nv) from (select p.id, count(c.id) nc, count(v.id) nv
  from p join u on u.id = p.owner left join c on c.pid = p.id left join v on v.pid = p.id
  where p.score < 50 and p.owner < 1000 group by p.id);
set explain off;
commit;
