-- Test 127: the review of the notes 4.141 - 4.147 (REVIEW-commits-2026-12-20.md), the fixes of the note 4.148.
-- Every table has a composite index over the join columns: the refresh collects the automatic multi-column
-- structure (the joint distinct count and the joint MCV list) for it.
-- P01 (defect 2): the self join of SU by its unique key (A, B); 50 rows, the table is read whole.
--   Fact: 50 rows (every row meets itself). The defect: the bias rule counted the pairs of two different rows
--   alone, the estimate fell to the floor of 1 row. Expected: the join has rows=50.
-- P02 (defect 3): the reciprocal join of the edges E by (SRC, DST) = (DST, SRC). The pair (1, 2) has 50 rows,
--   the pair (2, 1) has 1 row, 30 other pairs have no reverse pair. Fact: 50 x 1 + 1 x 50 = 100 rows.
--   The defect: the rule of one sample was applied to two different entries of the list: about 2 480 rows.
--   Expected: the join has rows=100.
-- P03 (defect 4): the self join of T by DEPT = DEPT and HORSE IS NOT DISTINCT FROM HORSE. 1 000 rows, 10
--   departments, 900 rows with HORSE NULL (90 per department), 100 rows with a unique HORSE.
--   Fact: 10 x 90 x 90 + 100 = 81 100 rows. The defect: a mixed key took the full keys alone: about 100 rows.
--   Expected: rows=81100 (about).
-- P04, a control: the same join with IS NOT DISTINCT FROM on both columns. Fact: 81 100 rows, the same on the
--   build with the defects.
-- P05 (defect 7): the semi-join of L into S by (A, B). L has 10 000 rows: (1, 1) 3 000 rows, (2, 2) 80 rows,
--   692 other pairs of 10 rows. S has 101 386 rows: (2, 2) 40 000 rows, 6 000 pairs of 10 rows that fill its
--   list, the 692 pairs of L with 2 rows each and (1, 1) with 2 rows - below the cut of the list. Every row of L
--   has a match. Fact: 10 000 rows. The defect: the one common entry of the lists (2, 2) declared (1, 1) absent
--   from S, the semi-join lost 0.3 of L: 7 000 rows. Expected: rows=10000 (about).
-- P06: the same as the anti-join. Fact: 0 rows. The defect: 3 000 rows. Expected: 1 row (the floor).
-- E01 - E06: the facts of P01 - P06.
-- D01 (defect 8): the expression statistics S_DUP, then the multi-column statistics with the same name.
--   The defect: both were created, DROP removed the expression one alone.
--   Expected: the second CREATE fails "Extended statistics "S_DUP" already exists"; S_DUP_ROWS = 0 after DROP.
-- N01 (defect 6): G has 20 000 rows with a unique (A, B), FULL stores the exact joint count 20 000. The table
--   grows to 300 000 rows (more than one pointer page: the pad does not compress), SAMPLE refreshes it.
--   The defect: the count 20 000 was carried as it is. Expected: G_ND = SCALED (the carried count grows with
--   the table: from 150 000 to 400 000 - the rows of the table are estimated by the density), the
--   fraction below 1.
-- N02 (defect 9): W has 20 000 wide rows (more than one pointer page), the named NDISTINCT statistics W_ND over
--   (A, B) with 20 000 distinct pairs. SAMPLE with BINS 1024 asks for more rows than the table has. The defect:
--   the count was not stored (NULL) when the sample read the whole table. Expected: W_ND = STORED.
-- Results (2026-12-20, Windows x64 Release, embedded):
--   case  fact    58313d13f7 (before)   v5.0-impr-opt-review16 (after)
--   P01   50      1                     50
--   P02   100     2 480.62              100
--   P03   81 100  1                     81 100
--   P04   81 100  80 189.10             81 100
--   P05   10 000  7 000                 10 000
--   P06   0       3 000                 1
--   D01   -       both created, S_DUP_ROWS = 1    CREATE fails, S_DUP_ROWS = 0
--   N01   -       NOT SCALED: 20000     SCALED (300 272)
--   N02   -       NOT STORED            STORED
-- The alias "tstrv26" has ExtendedStatistics = true, ShowExplainCardinality = true, SubQueryConversion = true.
set bail off;
set names utf8;
create database 'tstrv26' user SYSDBA default character set utf8;
create table su (a integer, b integer, v integer);
create index su_ab on su (a, b);
create table e (src integer, dst integer);
create index e_sd on e (src, dst);
create table t (dept integer, horse integer);
create index t_dh on t (dept, horse);
create table l (a integer, b integer);
create index l_ab on l (a, b);
create table s (a integer, b integer);
create index s_ab on s (a, b);
create table g (a integer, b integer, pad char(100));
create index g_ab on g (a, b);
create table w (a integer, b integer, pad char(1000));
create table x (c varchar(20), a integer, b integer);
commit;
set term ^;
execute block as
  declare i integer = 0;
begin
  while (i < 50) do
  begin
    insert into su (a, b, v) values (:i / 10, mod(:i, 10), :i);
    i = i + 1;
  end
  i = 0;
  while (i < 50) do
  begin
    insert into e (src, dst) values (1, 2);
    i = i + 1;
  end
  insert into e (src, dst) values (2, 1);
  i = 0;
  while (i < 30) do
  begin
    insert into e (src, dst) values (100 + :i, 200 + :i);
    i = i + 1;
  end
  i = 0;
  while (i < 1000) do
  begin
    insert into t (dept, horse) values (mod(:i, 10), iif(:i < 900, null, :i));
    i = i + 1;
  end
  i = 0;
  while (i < 10000) do
  begin
    if (i < 3000) then
      insert into l (a, b) values (1, 1);
    else if (i < 3080) then
      insert into l (a, b) values (2, 2);
    else
      insert into l (a, b) values (5000 + mod(:i, 692), mod(:i, 692));
    i = i + 1;
  end
  i = 0;
  while (i < 100000) do
  begin
    if (i < 40000) then
      insert into s (a, b) values (2, 2);
    else
      insert into s (a, b) values (1000 + mod(:i, 6000), mod(:i, 6000));
    i = i + 1;
  end
  i = 0;
  while (i < 692) do
  begin
    insert into s (a, b) values (5000 + :i, :i);
    insert into s (a, b) values (5000 + :i, :i);
    i = i + 1;
  end
  insert into s (a, b) values (1, 1);
  insert into s (a, b) values (1, 1);
  i = 0;
  while (i < 20000) do
  begin
    insert into g (a, b, pad) values (:i / 100, mod(:i, 100), rpad('', 100, uuid_to_char(gen_uuid())));
    insert into w (a, b, pad) values (:i / 100, mod(:i, 100), rpad('', 1000, uuid_to_char(gen_uuid())));
    i = i + 1;
  end
  insert into x (c, a, b) values ('a', 1, 1);
end^
set term ;^
commit;
alter database add extended statistics;
commit;
alter database refresh statistics full;
commit;

set explain on;
set planonly;
-- P01
select count(*) from su s1 join su s2 on s1.a = s2.a and s1.b = s2.b;
-- P02
select count(*) from e e1 join e e2 on e1.src = e2.dst and e1.dst = e2.src;
-- P03
select count(*) from t t1 join t t2 on t1.dept = t2.dept and t1.horse is not distinct from t2.horse;
-- P04
select count(*) from t t1 join t t2 on t1.dept is not distinct from t2.dept
  and t1.horse is not distinct from t2.horse;
-- P05
select count(*) from l where exists (select 1 from s where s.a = l.a and s.b = l.b);
-- P06
select count(*) from l where not exists (select 1 from s where s.a = l.a and s.b = l.b);
set planonly off;
set explain off;

select 'E01' q, count(*) c from su s1 join su s2 on s1.a = s2.a and s1.b = s2.b;
select 'E02' q, count(*) c from e e1 join e e2 on e1.src = e2.dst and e1.dst = e2.src;
select 'E03' q, count(*) c from t t1 join t t2 on t1.dept = t2.dept and t1.horse is not distinct from t2.horse;
select 'E04' q, count(*) c from t t1 join t t2 on t1.dept is not distinct from t2.dept
  and t1.horse is not distinct from t2.horse;
select 'E05' q, count(*) c from l where exists (select 1 from s where s.a = l.a and s.b = l.b);
select 'E06' q, count(*) c from l where not exists (select 1 from s where s.a = l.a and s.b = l.b);

-- D01
create extended statistics s_dup on x computed by (upper(c));
commit;
create extended statistics s_dup on x (a, b);
commit;
drop extended statistics s_dup;
commit;
select 'D01' q, (select count(*) from stat$multi_columns where stat$name = 'S_DUP') s_dup_rows
from rdb$database;

-- N01
set term ^;
execute block as
  declare i integer = 20000;
begin
  while (i < 300000) do
  begin
    insert into g (a, b, pad) values (:i / 100, mod(:i, 100), rpad('', 100, uuid_to_char(gen_uuid())));
    i = i + 1;
  end
end^
set term ;^
commit;
alter database refresh statistics sample for table g;
commit;
select 'N01' q, iif(stat$ndistinct between 150000 and 400000, 'SCALED',
  'NOT SCALED: ' || coalesce(stat$ndistinct, 'NULL')) g_nd,
  iif(stat$sample_fraction < 1, 'SAMPLED', 'WHOLE') g_read
from stat$multi_columns where stat$relation_name = 'G';

-- N02: the named statistics comes after FULL, no exact count of a previous pass is carried
create extended statistics w_nd on w (a, b) ndistinct;
commit;
alter database refresh statistics sample for table w bins 1024;
commit;
select 'N02' q, iif(stat$ndistinct is not null, 'STORED', 'NOT STORED') w_nd,
  (select count(*) from rdb$pages p join rdb$relations r on r.rdb$relation_id = p.rdb$relation_id
   where r.rdb$relation_name = 'W' and p.rdb$page_type = 4) w_pointer_pages
from stat$multi_columns where stat$name = 'W_ND';
