-- Test 95: a cached plan of NOT IN must not survive the drop of the NOT NULL constraint it relies on.
-- With SubQueryConversion = true and UseIntegrityConstraints = true a NOT IN whose keys are both declared
-- NOT NULL becomes an anti-join without the NULL semantics (the optimizer note 4.71).
-- The defect (hqbird 81b33197c9): a procedure, a function or a trigger compiled before
-- "ALTER TABLE ... ALTER COLUMN ... DROP NOT NULL" kept the anti-join plan. After a NULL was inserted into the
-- column it returned rows the NOT IN must not return, until the attachment was closed.
-- The alias "tstsqcic" must have SubQueryConversion = true and UseIntegrityConstraints = true.
-- T1 has the keys 1, 2, 3; T2 has the key 1. So "T1.K NOT IN (SELECT K FROM T2)" gives 2 rows.
-- After a NULL is inserted into T2.K the NOT IN gives 0 rows.
-- Expected: D01 2, D02 2, D03 2, D04 2 (the plans are compiled, the constraint is there);
--           D05 0, D06 0, D07 0, D08 0, D09 0 (the constraint is dropped, a NULL is inserted);
--           D10 2, D11 0 (the same for a NOT NULL domain: before and after ALTER DOMAIN ... DROP NOT NULL).
-- The build with the defect gives 2 in D05, D06 and D07 (the procedures and the function).
set bail off;
set names utf8;
create database 'tstsqcic' user SYSDBA default character set utf8;
create domain dnn as integer not null;
create table t1 (id int not null primary key, k int not null);
create table t2 (k int not null);
create table t3 (k dnn);
create table lg (id int not null primary key, c int);
commit;
insert into t1 values (1, 1);
insert into t1 values (2, 2);
insert into t1 values (3, 3);
insert into t2 values (1);
insert into t3 values (1);
commit;
set term ^;
-- a selectable procedure
create procedure ps returns (c int) as begin
  select count(*) from t1 where t1.k not in (select t2.k from t2) into :c;
  suspend;
end^
-- an executable procedure
create procedure pe returns (c int) as begin
  select count(*) from t1 where t1.k not in (select t2.k from t2) into :c;
end^
create function fn returns int as declare c int; begin
  select count(*) from t1 where t1.k not in (select t2.k from t2) into :c;
  return c;
end^
create trigger lg_bi for lg before insert as begin
  select count(*) from t1 where t1.k not in (select t2.k from t2) into new.c;
end^
-- the key of the inner side is NOT NULL through its domain
create procedure pd returns (c int) as begin
  select count(*) from t1 where t1.k not in (select t3.k from t3) into :c;
  suspend;
end^
set term ;^
commit;
select rdb$config_name, rdb$config_value from rdb$config
  where rdb$config_name in ('SubQueryConversion', 'UseIntegrityConstraints') order by 1;
set list on;
select 'D01' q, c from ps;
set term ^;
execute block returns (q varchar(3), c int) as begin
  q = 'D02'; execute procedure pe returning_values :c; suspend;
end^
set term ;^
select 'D03' q, fn() c from rdb$database;
insert into lg (id) values (1);
select 'D04' q, c from lg where id = 1;
select 'D10' q, c from pd;
commit;
-- the constraint is dropped, the plans stay compiled in this attachment
alter table t2 alter column k drop not null;
alter domain dnn drop not null;
commit;
insert into t2 values (null);
insert into t3 values (null);
commit;
select 'D05' q, c from ps;
set term ^;
execute block returns (q varchar(3), c int) as begin
  q = 'D06'; execute procedure pe returning_values :c; suspend;
end^
set term ;^
select 'D07' q, fn() c from rdb$database;
insert into lg (id) values (2);
select 'D08' q, c from lg where id = 2;
select 'D09' q, count(*) c from t1 where t1.k not in (select t2.k from t2);
select 'D11' q, c from pd;
commit;
drop database;
