-- Test 96: a LEFT JOIN whose null-supplying side is a virtual table (MON$, RDB$CONFIG) must not crash the server.
-- The optimizer note 4.76: a left join over a plain table is lifted into the join order of its RSE; the
-- null-supplying side becomes a stream step (a plain table) or a river step (a table expression).
-- The defect (hqbird 80410e4b1a): a virtual table is not a plain table, so it was taken as a river step. A
-- river is compiled into a record source of its own, a table is not: the null pointer was dereferenced in
-- Optimizer::compile and the server stopped with an access violation at the prepare of the statement.
-- An external table took the same way (not tested here: it needs ExternalFileAccess).
-- The alias "tstsqc" must have SubQueryConversion = true in databases.conf (the defect does not depend on it).
-- Expected: V01 5 1, V02 2 1, V03 5 5, V04 5 1, V05 5 1 4, V06 5 5, V07 5 1.
-- The build with the defect prints nothing after the header of the config: isql ends with a lost connection.
set bail off;
set names utf8;
create database 'tstsqc' user SYSDBA default character set utf8;
create table u (id int not null primary key, j int);
create table p (id int not null primary key, k int);
commit;
insert into u values (1, 1);
insert into u values (2, 1);
insert into u values (3, 2);
insert into u values (4, 2);
insert into u values (5, null);
insert into p select id, mod(id, 2) from u;
commit;
set list on;
-- the plain left join: the dialect of the database is 3
select 'V01' q, count(*) c, count(m.mon$sql_dialect) m from u left join mon$database m on m.mon$sql_dialect = u.id;
-- an inner join after the left join
select 'V02' q, count(*) c, count(m.mon$sql_dialect) m from u left join mon$database m on m.mon$sql_dialect = u.id
  join p on p.id = u.id where p.k = 1 and u.id > 1;
-- a condition without the preserved side
select 'V03' q, count(*) c, count(c.rdb$config_id) m from u left join rdb$config c on c.rdb$config_name = 'SubQueryConversion'
  join p on p.id = u.id;
select 'V04' q, count(*) c, count(a.mon$attachment_id) m from u left join mon$attachments a
  on a.mon$attachment_id = current_connection and u.id = 2 join p on p.id = u.id;
-- the virtual table and a plain table, both null-supplying
select 'V05' q, count(*) c, count(m.mon$sql_dialect) m, count(p.id) cp from u left join mon$database m on m.mon$sql_dialect = u.id
  left join p on p.id = u.id and p.id <> 3;
-- the virtual table on the preserved side, and in a derived table
select 'V06' q, count(*) c, count(u.id) m from mon$database m left join u on u.id <= m.mon$sql_dialect + 2;
select 'V07' q, count(*) c, count(m.d) m from u left join (select mon$sql_dialect d from mon$database) m on m.d = u.id
  join p on p.id = u.id;
commit;
drop database;
