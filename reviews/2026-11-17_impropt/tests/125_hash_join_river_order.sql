-- Test 125: the order of the hashed rivers in an inner hash join of three rivers on one key.
-- Three tables without an index on the key K: RO_WIDE (2 000 rows, two long columns, 12 073 bytes in a
-- record buffer), RO_BIG (50 000 rows, 73 bytes), RO_SMALL (10 000 rows, 73 bytes). 500 values of the key.
-- The join returns 4 000 000 rows: 4 x 100 x 20 rows for every value.
-- The hash join reads the first river as a stream and stores the other rivers in record buffers. It reads
-- the last stored river once for every row it returns, and it copies the stored record every time.
-- The defect (hqbird cbf5ad30a4): the river with the most rows led the join, and the other rivers kept the
-- order of the FROM clause. RO_WIDE was the last river: the join copied a record of 12 073 bytes
-- 4 000 000 times (IMDB job-complex 19 was 14 % slower for the same reason).
-- Expected, P01 and P02 (the same plan for both orders of the FROM clause):
--   Hash Join (inner)
--     -> Table "RO_BIG" as "B" Full Scan
--     -> Record Buffer (record length: 12073) -> Table "RO_WIDE" as "W" Full Scan
--     -> Record Buffer (record length: 73)    -> Table "RO_SMALL" as "S" Full Scan
--   PLAN HASH (B NATURAL, W NATURAL, S NATURAL)
-- RO_BIG leads: it has the most rows. RO_SMALL is the last river: it has the smallest buffer (the rows
-- times the record). The build with the defect gives PLAN HASH (B NATURAL, S NATURAL, W NATURAL) for P01.
-- Expected, E01: C = 4000000, P1 = 1000, V = 0, B = 0 on every build.
-- Time of E01 with all the columns in MIN, one run: 1.57 s with the defect, 1.04 s without it.
-- The alias "tstrv24" has no parameters in databases.conf.
set bail off;
set names utf8;
create database 'tstrv24' user SYSDBA default character set utf8;
create table ro_wide (id integer not null, k varchar(10), pad1 varchar(1500), pad2 varchar(1500));
create table ro_big (id integer not null, k varchar(10));
create table ro_small (id integer not null, k varchar(10), v integer);
commit;
set term ^;
execute block as
  declare i integer = 0;
begin
  while (i < 50000) do
  begin
    if (i < 2000) then
      insert into ro_wide (id, k, pad1, pad2)
        values (:i, 'K' || mod(:i, 500), rpad('a' || :i, 1000, 'x'), rpad('b' || :i, 1000, 'y'));
    if (i < 10000) then
      insert into ro_small (id, k, v) values (:i, 'K' || mod(:i, 500), :i);
    insert into ro_big (id, k) values (:i, 'K' || mod(:i, 500));
    i = i + 1;
  end
end^
set term ;^
commit;
set explain on;
set planonly;
-- P01
select count(*), min(w.pad1), min(w.pad2), min(s.v), min(b.id)
from ro_big b, ro_small s, ro_wide w
where b.k = w.k and s.k = b.k;
-- P02
select count(*), min(w.pad1), min(w.pad2), min(s.v), min(b.id)
from ro_wide w, ro_small s, ro_big b
where b.k = w.k and s.k = b.k;
set planonly off;
set explain off;
set list on;
select 'E01' q, count(*) c, min(char_length(w.pad1)) p1, min(s.v) v, min(b.id) b
from ro_big b, ro_small s, ro_wide w
where b.k = w.k and s.k = b.k;
commit;
drop database;
