set bail off;
set list on;
create table t1 (id int not null primary key, k int not null);
create table t2 (k int not null);
commit;
insert into t1 values (1, 1); insert into t1 values (2, 2); insert into t1 values (3, 3);
insert into t2 values (1);
commit;
set term ^;
create procedure pr returns (c int) as begin
  select count(*) from t1 where t1.k not in (select t2.k from t2) into :c;
  suspend;
end^
set term ;^
commit;
select 'DD01' q, c from pr;
alter table t2 alter column k drop not null;
commit;
insert into t2 values (null);
commit;
select 'DD02' q, c from pr;
select 'DD03' q, count(*) c from t1 where t1.k not in (select t2.k from t2);
commit;
connect 'cf1' user SYSDBA;
select 'DD04' q, c from pr;
-- a NOT NULL column added to a table with rows: what do the old rows return?
create table t3 (id int not null primary key);
commit;
insert into t3 values (1); insert into t3 values (2); insert into t3 values (3);
commit;
alter table t3 add z int not null;
commit;
select 'DD05' q, count(*) c, count(z) cz, sum(z) sz from t3;
select 'DD06' q, count(*) c from t3 where t3.id not in (select b.z from t3 b);
insert into t3 values (7, 2);
commit;
select 'DD07' q, count(*) c from t3 where t3.id not in (select b.z from t3 b);
drop table t3;
drop procedure pr; drop table t1; drop table t2;
commit;
