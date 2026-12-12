-- Test 110: the semi-join of the notes 4.102 and 4.104 next to the rest of the plan (the note 4.107).
-- The same tables are made in three databases:
--   "tstrv11"    - SubQueryConversion: the reference results and plans;
--   "tstrv11sj"  - SubQueryConversion, SpecialJoinOrderByCost (4.104);
--   "tstrv11all" - SubQueryConversion, SpecialJoinOrderByCost, TableExpressionJoinByCost (4.102-4.104).
-- Every query prints its tag and its count; the count of a tag is the same in every database. The reads of
-- the tables are printed after every query (SET PER_TABLE_STATS).
--
-- H1 (the shape of DSB Q10): C x CA give 29 rows, the conditions of CD keep none of them. The condition
--    "EXISTS (W) OR EXISTS (W2)" of C runs two sub-queries for a row, each of them reads W or W2 whole.
--    "tstrv11": the condition stands above the joins, no sub-query runs (W, W2 are not read).
--    "tstrv11sj", "tstrv11all": the semi-join with S is moved before CD. Before the change the condition was
--    evaluated before the semi-join, for the 29 rows: W 87000 and W2 87000 natural reads. After it the
--    condition waits for the end of the joins, in the filter above the plan: W, W2 are not read. CD is looked up
--    for the 4 rows the semi-join keeps (29 lookups in "tstrv11").
-- H2: the join after the semi-join (O, three rows for a row of C) multiplies the rows: the plan and the reads
--    are the same in the three databases, before and after the change (W 261000, W2 261000).
-- E1 (the shape of DSB Q23): two semi-joins over table expressions. The second one (BIG, 200000 rows) is
--    joined first, by the hash join. The first one (B, grouped, HAVING leaves no row) has a cheap lookup by
--    B_K. "tstrv11": both are hash joins; the outer one reads B first (30000 rows), finds it empty and ends:
--    BIG is not read. "tstrv11all" before the change: the nested loops for B - F and BIG are read whole
--    (BIG 200000 natural reads) for lookups that find nothing. After it: the hash join is kept, B is 12 % of
--    the work of the leading side before its first row; BIG is not read.
-- E2: the same sub-query over F alone: the leading side gives its first row at once, the method is chosen
--    by the price as before.
-- E3: NOT IN / NOT EXISTS over the same expression: an anti-join gains nothing from an empty sub-query, the
--    method is chosen by the price as before.
set bail off;

create database 'tstrv11' user SYSDBA default character set utf8;
create table c (id int not null, addr int, bm int, cd int);
create table ca (id int not null, county int);
create table cd (id int not null, g int);
create table s (id int not null, c_id int, p int);
create table w (id int not null, c_id int, x int);
create table w2 (id int not null, c_id int, x int);
create table o (id int not null, c_id int);
create table f (id int not null, k int, cu int, v int);
create table b (id int not null, k int, q int);
create table big (id int not null, cu int, amt int);
commit;
set term ^;
execute block as declare i int = 1; begin
  while (i <= 20000) do begin
    insert into c values (:i, mod(hash('a' || :i), 5000) + 1, mod(hash('b' || :i), 12) + 1, mod(hash('c' || :i), 100000) + 1);
    insert into f values (:i, mod(:i * 3, 6000) + 1, mod(:i, 5000) + 1, mod(:i, 50));
    i = i + 1;
  end
  i = 1;
  while (i <= 5000) do begin insert into ca values (:i, mod(:i, 250)); i = i + 1; end
  i = 1;
  while (i <= 100000) do begin insert into cd values (:i, mod(:i, 10)); i = i + 1; end
  i = 1;
  while (i <= 60000) do begin insert into o values (:i, mod(:i, 20000) + 1); i = i + 1; end
  i = 1;
  while (i <= 60000) do begin insert into s values (:i, mod(hash('s' || :i), 20000) + 1, mod(hash('p' || :i), 100)); i = i + 1; end
  i = 1;
  while (i <= 3000) do begin
    insert into w values (:i, mod(hash('w' || :i), 20000) + 1, mod(:i, 2));
    insert into w2 values (:i, mod(hash('v' || :i), 20000) + 1, mod(:i, 2));
    i = i + 1;
  end
  i = 1;
  while (i <= 30000) do begin insert into b values (:i, mod(:i, 3000) + 1, :i); i = i + 1; end
  i = 1;
  while (i <= 200000) do begin insert into big values (:i, mod(:i, 5000) + 1, mod(:i, 7)); i = i + 1; end
end^
set term ;^
commit;
alter table c add constraint c_pk primary key (id);
alter table ca add constraint ca_pk primary key (id);
alter table cd add constraint cd_pk primary key (id);
alter table s add constraint s_pk primary key (id);
alter table f add constraint f_pk primary key (id);
alter table b add constraint b_pk primary key (id);
alter table big add constraint big_pk primary key (id);
create index ca_county on ca (county);
create index b_k on b (k);
create index o_c on o (c_id);
commit;

set heading off;
set explain on;
set per_table_stats on;
select 'H1', count(*) from c, ca, cd
where c.addr = ca.id and ca.county in (1, 2) and c.bm in (4, 8) and cd.id = c.cd and cd.g = 1
  and exists (select 1 from s where s.c_id = c.id and s.p between 31 and 41)
  and (exists (select 1 from w where w.c_id = c.id and w.x = 1) or exists (select 1 from w2 where w2.c_id = c.id and w2.x = 1));
select 'H2', count(*) from c, ca, o
where c.addr = ca.id and ca.county in (1, 2) and c.bm in (4, 8) and o.c_id = c.id
  and exists (select 1 from s where s.c_id = c.id and s.p between 31 and 41)
  and (exists (select 1 from w where w.c_id = c.id and w.x = 1) or exists (select 1 from w2 where w2.c_id = c.id and w2.x = 1));
select 'E1', count(*) from f
where f.v = 7
  and f.k in (select g.k from (select b.k, count(*) n from b group by b.k having count(*) > 50) g)
  and f.cu in (select h.cu from (select big.cu, sum(big.amt) sm from big group by big.cu having sum(big.amt) > 0) h);
select 'E2', count(*) from f
where f.v = 7
  and f.k in (select g.k from (select b.k, count(*) n from b group by b.k having count(*) > 5) g);
select 'E3', count(*) from f
where f.v = 7
  and not exists (select 1 from (select b.k, count(*) n from b group by b.k having count(*) > 50) g where g.k = f.k)
  and f.cu in (select h.cu from (select big.cu, sum(big.amt) sm from big group by big.cu having sum(big.amt) > 0) h);
set per_table_stats off;
set explain off;
commit;

create database 'tstrv11sj' user SYSDBA default character set utf8;
create table c (id int not null, addr int, bm int, cd int);
create table ca (id int not null, county int);
create table cd (id int not null, g int);
create table s (id int not null, c_id int, p int);
create table w (id int not null, c_id int, x int);
create table w2 (id int not null, c_id int, x int);
create table o (id int not null, c_id int);
create table f (id int not null, k int, cu int, v int);
create table b (id int not null, k int, q int);
create table big (id int not null, cu int, amt int);
commit;
set term ^;
execute block as declare i int = 1; begin
  while (i <= 20000) do begin
    insert into c values (:i, mod(hash('a' || :i), 5000) + 1, mod(hash('b' || :i), 12) + 1, mod(hash('c' || :i), 100000) + 1);
    insert into f values (:i, mod(:i * 3, 6000) + 1, mod(:i, 5000) + 1, mod(:i, 50));
    i = i + 1;
  end
  i = 1;
  while (i <= 5000) do begin insert into ca values (:i, mod(:i, 250)); i = i + 1; end
  i = 1;
  while (i <= 100000) do begin insert into cd values (:i, mod(:i, 10)); i = i + 1; end
  i = 1;
  while (i <= 60000) do begin insert into o values (:i, mod(:i, 20000) + 1); i = i + 1; end
  i = 1;
  while (i <= 60000) do begin insert into s values (:i, mod(hash('s' || :i), 20000) + 1, mod(hash('p' || :i), 100)); i = i + 1; end
  i = 1;
  while (i <= 3000) do begin
    insert into w values (:i, mod(hash('w' || :i), 20000) + 1, mod(:i, 2));
    insert into w2 values (:i, mod(hash('v' || :i), 20000) + 1, mod(:i, 2));
    i = i + 1;
  end
  i = 1;
  while (i <= 30000) do begin insert into b values (:i, mod(:i, 3000) + 1, :i); i = i + 1; end
  i = 1;
  while (i <= 200000) do begin insert into big values (:i, mod(:i, 5000) + 1, mod(:i, 7)); i = i + 1; end
end^
set term ;^
commit;
alter table c add constraint c_pk primary key (id);
alter table ca add constraint ca_pk primary key (id);
alter table cd add constraint cd_pk primary key (id);
alter table s add constraint s_pk primary key (id);
alter table f add constraint f_pk primary key (id);
alter table b add constraint b_pk primary key (id);
alter table big add constraint big_pk primary key (id);
create index ca_county on ca (county);
create index b_k on b (k);
create index o_c on o (c_id);
commit;

set heading off;
set explain on;
set per_table_stats on;
select 'H1', count(*) from c, ca, cd
where c.addr = ca.id and ca.county in (1, 2) and c.bm in (4, 8) and cd.id = c.cd and cd.g = 1
  and exists (select 1 from s where s.c_id = c.id and s.p between 31 and 41)
  and (exists (select 1 from w where w.c_id = c.id and w.x = 1) or exists (select 1 from w2 where w2.c_id = c.id and w2.x = 1));
select 'H2', count(*) from c, ca, o
where c.addr = ca.id and ca.county in (1, 2) and c.bm in (4, 8) and o.c_id = c.id
  and exists (select 1 from s where s.c_id = c.id and s.p between 31 and 41)
  and (exists (select 1 from w where w.c_id = c.id and w.x = 1) or exists (select 1 from w2 where w2.c_id = c.id and w2.x = 1));
select 'E1', count(*) from f
where f.v = 7
  and f.k in (select g.k from (select b.k, count(*) n from b group by b.k having count(*) > 50) g)
  and f.cu in (select h.cu from (select big.cu, sum(big.amt) sm from big group by big.cu having sum(big.amt) > 0) h);
select 'E2', count(*) from f
where f.v = 7
  and f.k in (select g.k from (select b.k, count(*) n from b group by b.k having count(*) > 5) g);
select 'E3', count(*) from f
where f.v = 7
  and not exists (select 1 from (select b.k, count(*) n from b group by b.k having count(*) > 50) g where g.k = f.k)
  and f.cu in (select h.cu from (select big.cu, sum(big.amt) sm from big group by big.cu having sum(big.amt) > 0) h);
set per_table_stats off;
set explain off;
commit;

create database 'tstrv11all' user SYSDBA default character set utf8;
create table c (id int not null, addr int, bm int, cd int);
create table ca (id int not null, county int);
create table cd (id int not null, g int);
create table s (id int not null, c_id int, p int);
create table w (id int not null, c_id int, x int);
create table w2 (id int not null, c_id int, x int);
create table o (id int not null, c_id int);
create table f (id int not null, k int, cu int, v int);
create table b (id int not null, k int, q int);
create table big (id int not null, cu int, amt int);
commit;
set term ^;
execute block as declare i int = 1; begin
  while (i <= 20000) do begin
    insert into c values (:i, mod(hash('a' || :i), 5000) + 1, mod(hash('b' || :i), 12) + 1, mod(hash('c' || :i), 100000) + 1);
    insert into f values (:i, mod(:i * 3, 6000) + 1, mod(:i, 5000) + 1, mod(:i, 50));
    i = i + 1;
  end
  i = 1;
  while (i <= 5000) do begin insert into ca values (:i, mod(:i, 250)); i = i + 1; end
  i = 1;
  while (i <= 100000) do begin insert into cd values (:i, mod(:i, 10)); i = i + 1; end
  i = 1;
  while (i <= 60000) do begin insert into o values (:i, mod(:i, 20000) + 1); i = i + 1; end
  i = 1;
  while (i <= 60000) do begin insert into s values (:i, mod(hash('s' || :i), 20000) + 1, mod(hash('p' || :i), 100)); i = i + 1; end
  i = 1;
  while (i <= 3000) do begin
    insert into w values (:i, mod(hash('w' || :i), 20000) + 1, mod(:i, 2));
    insert into w2 values (:i, mod(hash('v' || :i), 20000) + 1, mod(:i, 2));
    i = i + 1;
  end
  i = 1;
  while (i <= 30000) do begin insert into b values (:i, mod(:i, 3000) + 1, :i); i = i + 1; end
  i = 1;
  while (i <= 200000) do begin insert into big values (:i, mod(:i, 5000) + 1, mod(:i, 7)); i = i + 1; end
end^
set term ;^
commit;
alter table c add constraint c_pk primary key (id);
alter table ca add constraint ca_pk primary key (id);
alter table cd add constraint cd_pk primary key (id);
alter table s add constraint s_pk primary key (id);
alter table f add constraint f_pk primary key (id);
alter table b add constraint b_pk primary key (id);
alter table big add constraint big_pk primary key (id);
create index ca_county on ca (county);
create index b_k on b (k);
create index o_c on o (c_id);
commit;

set heading off;
set explain on;
set per_table_stats on;
select 'H1', count(*) from c, ca, cd
where c.addr = ca.id and ca.county in (1, 2) and c.bm in (4, 8) and cd.id = c.cd and cd.g = 1
  and exists (select 1 from s where s.c_id = c.id and s.p between 31 and 41)
  and (exists (select 1 from w where w.c_id = c.id and w.x = 1) or exists (select 1 from w2 where w2.c_id = c.id and w2.x = 1));
select 'H2', count(*) from c, ca, o
where c.addr = ca.id and ca.county in (1, 2) and c.bm in (4, 8) and o.c_id = c.id
  and exists (select 1 from s where s.c_id = c.id and s.p between 31 and 41)
  and (exists (select 1 from w where w.c_id = c.id and w.x = 1) or exists (select 1 from w2 where w2.c_id = c.id and w2.x = 1));
select 'E1', count(*) from f
where f.v = 7
  and f.k in (select g.k from (select b.k, count(*) n from b group by b.k having count(*) > 50) g)
  and f.cu in (select h.cu from (select big.cu, sum(big.amt) sm from big group by big.cu having sum(big.amt) > 0) h);
select 'E2', count(*) from f
where f.v = 7
  and f.k in (select g.k from (select b.k, count(*) n from b group by b.k having count(*) > 5) g);
select 'E3', count(*) from f
where f.v = 7
  and not exists (select 1 from (select b.k, count(*) n from b group by b.k having count(*) > 50) g where g.k = f.k)
  and f.cu in (select h.cu from (select big.cu, sum(big.amt) sm from big group by big.cu having sum(big.amt) > 0) h);
set per_table_stats off;
set explain off;
commit;
