-- Test 97: a hash anti-join under a hash semi-join must not fail with "no current record for fetch operation".
-- With SubQueryConversion = true "ID IN (SELECT ... WHERE KN NOT IN (...))" is a semi-join over an anti-join.
-- The anti-join gives a row of its outer side out when the inner side has no match. The hash semi-join above
-- stores the rows of its inner side in a record buffer, and the buffer reads the fields of every stream
-- below, the inner stream of the anti-join among them.
-- The defect (hqbird 80410e4b1a): the fix of the note 4.77 makes the records of the inner side NULL in the
-- nested loop anti-join only. The hash anti-join left them as they were: with an empty inner table there
-- was no record at all and the statement failed with "no current record for fetch operation".
-- The alias "tstsqc" must have SubQueryConversion = true in databases.conf.
-- Expected: 3000 in every case (E01 - E06), no error. The build with the defect fails in E02, E03 and E04.
set bail off;
set names utf8;
create database 'tstsqc' user SYSDBA default character set utf8;
create table ni_log (id integer not null primary key, note varchar(10));
create table ni_a (id integer not null primary key, kn integer);
create index ni_a_kn on ni_a (kn);
create table ni_b (kn integer);
create index ni_b_kn on ni_b (kn);
create table ni_c (kn integer);
commit;
set term ^;
execute block as
  declare i integer = 1;
begin
  while (i <= 3000) do
  begin
    insert into ni_log (id) values (:i);
    insert into ni_a (id, kn) values (:i, :i);
    i = i + 1;
  end
end^
set term ;^
commit;
set list on;
-- the inner table of the anti-join is empty and has an index on the key: the nested loop anti-join
select 'E01' q, count(*) c from ni_log where id in
  (select a.id from ni_a a where a.kn not in (select b.kn from ni_b b));
-- no index on the key: the null-aware hash anti-join, the inner side is empty
select 'E02' q, count(*) c from ni_log where id in
  (select a.id from ni_a a where a.kn not in (select c.kn from ni_c c));
-- the hash anti-join of NOT EXISTS
select 'E03' q, count(*) c from ni_log where id in
  (select a.id from ni_a a where not exists (select 1 from ni_c c where c.kn = a.kn));
select 'E04' q, count(*) c from ni_log where id in
  (select a.id from ni_a a where not exists (select 1 from ni_c c where c.kn + 0 = a.kn + 0));
-- the inner table has one row that matches nothing
insert into ni_c values (5000);
commit;
select 'E05' q, count(*) c from ni_log where id in
  (select a.id from ni_a a where a.kn not in (select c.kn from ni_c c));
select 'E06' q, count(*) c from ni_log where id in
  (select a.id from ni_a a where not exists (select 1 from ni_c c where c.kn + 0 = a.kn + 0));
commit;
drop database;
