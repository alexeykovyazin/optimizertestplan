-- Test 94: WITH LOCK over a semi-join or an anti-join under FIRST / SKIP must not change the locked records.
-- With SubQueryConversion = true the EXISTS, IN, NOT EXISTS and NOT IN sub-queries become special joins.
-- A stream that is not marked for update is read partially: only the head of the record, up to the last
-- field the query refers to. VIO_writelock writes the record anew from what was read.
-- The defect (hqbird 81b33197c9): with FIRST or SKIP the lock flag is on an RSE of its own above the special
-- join, the leading stream was not marked for update, and the first locked row lost the fields after the
-- last referenced one (they became zeros and empty strings). A ROLLBACK did not bring them back.
-- The alias "tstsqc" must have SubQueryConversion = true in databases.conf.
-- Every case prints the number of the locked rows (C) and the checksum of the table (H) inside the
-- transaction and after the ROLLBACK or the COMMIT.
-- Expected: H is the same in every line (the value of W00). The build with the defect changes H from W01 on.
-- Expected C: W01 30, W03 30, W05 30, W07 30, W09 20, W11 225, W13 25, W15 30.
set bail off;
set names utf8;
create database 'tstsqc' user SYSDBA default character set utf8;
create table p (id int not null primary key, k int, j int, x int, n numeric(10,2), s varchar(10), t varchar(20));
create table d (id int not null primary key, k int, j int, x int);
create table g (k int, j int);
commit;
set term ^;
execute block as
  declare i int = 1;
  declare h int;
begin
  while (i <= 500) do
  begin
    h = mod(i * 7919 + 13, 100003);
    insert into p (id, k, j, x, n, s, t) values (:i,
      iif(mod(:i, 10) = 0, null, mod(:h, 60)),
      iif(mod(:i, 7) = 0, null, mod(:h, 5) + 1),
      mod(:i, 4) + 1,
      mod(:h, 60) + 0.25,
      'row' || :i,
      'tail ' || :h);
    i = i + 1;
  end
  i = 1;
  while (i <= 800) do
  begin
    h = mod(i * 104729 + 7, 100019);
    insert into d (id, k, j, x) values (:i,
      iif(mod(:i, 9) = 0, null, mod(:h, 40) * 2),
      iif(mod(:i, 5) = 0, null, mod(:h, 5)),
      mod(:i, 3));
    i = i + 1;
  end
end^
set term ;^
commit;
insert into g select k, j from d where k is not null;
commit;
create view chk as
  select count(*) c, sum(hash(id || '|' || coalesce(k, -1) || '|' || coalesce(j, -1) || '|' || x || '|' || n || '|' || s || '|' || t)) h from p;
commit;
select rdb$config_value from rdb$config where rdb$config_name = 'SubQueryConversion';
set list on;
select 'W00' q, h from chk;
set term ^;
-- W01, W02: FIRST over a semi-join (EXISTS)
execute block returns (q varchar(5), c int, h int128) as declare i int; begin
  q = 'W01'; c = 0;
  for select first 30 p.id from p where exists (select 1 from d where d.k = p.k) with lock into :i do c = c + 1;
  select h from chk into :h;
  suspend;
end^
rollback^
select 'W02' q, h from chk^
-- W03, W04: FIRST and SKIP over an anti-join (NOT EXISTS)
execute block returns (q varchar(5), c int, h int128) as declare i int; begin
  q = 'W03'; c = 0;
  for select first 30 skip 5 p.id from p where not exists (select 1 from d where d.k = p.k) with lock into :i do c = c + 1;
  select h from chk into :h;
  suspend;
end^
rollback^
select 'W04' q, h from chk^
-- W05, W06: ROWS over a semi-join (IN)
execute block returns (q varchar(5), c int, h int128) as declare i int; begin
  q = 'W05'; c = 0;
  for select p.id from p where p.k in (select d.k from d) rows 11 to 40 with lock into :i do c = c + 1;
  select h from chk into :h;
  suspend;
end^
rollback^
select 'W06' q, h from chk^
-- W07, W08: FIRST over the anti-join of NOT IN with both keys proven not NULL
execute block returns (q varchar(5), c int, h int128) as declare i int; begin
  q = 'W07'; c = 0;
  for select first 30 p.id from p where p.k is not null and p.k not in (select d.k from d where d.k is not null and d.x = 1) with lock into :i do c = c + 1;
  select h from chk into :h;
  suspend;
end^
rollback^
select 'W08' q, h from chk^
-- W09, W10: FIRST over the null-aware anti-join of NOT IN (the inner key has no index)
execute block returns (q varchar(5), c int, h int128) as declare i int; begin
  q = 'W09'; c = 0;
  for select first 20 p.id from p where p.j not in (select g.j from g where g.j > 3) with lock into :i do c = c + 1;
  select h from chk into :h;
  suspend;
end^
rollback^
select 'W10' q, h from chk^
-- W11, W12: no FIRST (the case of the note 4.73), a semi-join
execute block returns (q varchar(5), c int, h int128) as declare i int; begin
  q = 'W11'; c = 0;
  for select p.id from p where exists (select 1 from d where d.k = p.k) with lock into :i do c = c + 1;
  select h from chk into :h;
  suspend;
end^
rollback^
select 'W12' q, h from chk^
-- W13, W14: FIRST over two sub-queries, a semi-join and an anti-join
execute block returns (q varchar(5), c int, h int128) as declare i int; begin
  q = 'W13'; c = 0;
  for select first 25 p.id from p where exists (select 1 from d where d.k = p.k) and not exists (select 1 from d d2 where d2.j = p.j and d2.x = 7) with lock into :i do c = c + 1;
  select h from chk into :h;
  suspend;
end^
rollback^
select 'W14' q, h from chk^
-- W15, W16: FIRST over a semi-join, the transaction is committed
execute block returns (q varchar(5), c int, h int128) as declare i int; begin
  q = 'W15'; c = 0;
  for select first 30 p.id from p where exists (select 1 from d where d.k = p.k) order by p.id desc with lock into :i do c = c + 1;
  select h from chk into :h;
  suspend;
end^
commit^
select 'W16' q, h from chk^
set term ;^
drop database;
