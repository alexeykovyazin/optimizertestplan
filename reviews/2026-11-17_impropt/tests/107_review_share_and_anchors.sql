-- Test 107: the fixes after the review of the optimizer notes 4.88-4.93 (the note 4.94).
-- The aliases: "tstrv8no" (ShowExplainCardinality, SubQueryConversion; no extended statistics), "tstrv8"
-- (the same and ExtendedStatistics, UseIntegrityConstraints), "tstrv8s" (ExtendedStatistics,
-- ShowExplainCardinality, SubQueryConversion).
-- Every query prints its tag and COUNT(*); the estimate is the "rows=" of the join (or of the filter) in the
-- explained plan above the result. show107.py in results/review_notes_488_493_1205 prints tag, fact, estimate.
-- Expected estimates (the estimate of the build before the fixes is in brackets):
--   A1 NOT IN without statistics: about a half of C, 53000 (1).
--   B1 NOT IN by an expression key: 50000 (1).            B2 NOT EXISTS by the foreign key and D > D: 50000 (1).
--   B3 EXISTS by the foreign key and D > D: 50000 (100000). B4 LEFT JOIN ... IS NULL with D > D: 50000 (1).
--   B5 the same NOT EXISTS for 19 rows, nested loops: 9.5 (1).
--   B6 LEFT JOIN ... IS NULL by the keys alone: 97450 (97450, a control).
--   B7 the lifted left join by a primary key: 100000 (150000). B8 the lifted left join by SI.K: 200040 (a control).
--   B9 IS NOT DISTINCT FROM NULL on a segment of a composite index: the join 90000 (1000, one row of TN per probe).
--   B10 NOT EXISTS by SI.K = C.D (2.55% of C match) and SI.ID <> C.E: 98725 (50000 before the note 4.95).
--   B11 the same EXISTS: 1275 (50000). B12 the same LEFT JOIN ... IS NULL: 98725 (50000).
--   C1 ID > 399899 with sampled statistics: 100 (1 to 6: the last data page was not found).
--   C2 semi-join with V > 133303, sampled: about 105 (1, the fact 30). C3 V < 30, sampled: 30 to 130 (90 to 1000, the fact 90).
--   C4 the same semi-join with FULL statistics: about 1360. C5 V >= 133500 (no rows), FULL statistics: 1.
-- C1-C3 use a random sample: the numbers differ a little between two runs.
set bail off;
create database 'tstrv8no' user SYSDBA default character set utf8;
create table p (id int not null primary key, d int);
create table c (id int not null primary key, pid int not null references p(id), d int, e int, nm varchar(20));
create table si (id int not null primary key, k int not null, kn int, nm varchar(20));
create table man (code_man int not null primary key, x int);
create table tn (id int not null primary key, code_man int, dep int);
create index tn_dep_man on tn (dep, code_man);
commit;
set term ^;
execute block as declare i int = 0; begin
  while (i < 1000) do begin
    insert into p values (:i, :i);
    insert into man values (:i, mod(:i, 7));
    i = i + 1;
  end
  i = 0;
  while (i < 100000) do begin
    insert into c values (:i, mod(:i, 1000), mod(:i, 2000), mod(:i, 102), 'n' || mod(:i, 300));
    insert into tn values (:i, mod(:i, 1000), iif(mod(:i, 10) = 0, mod(:i, 5000) / 10, null));
    i = i + 1;
  end
  i = 0;
  while (i < 153) do begin insert into si values (:i, mod(:i, 51), mod(:i, 51), 'N' || mod(:i, 51)); i = i + 1; end
end^
set term ;^
commit;
set explain on;
select 'A1' as tag, count(*) from c where c.d not in (select si.kn from si);
set explain off;
commit;

create database 'tstrv8' user SYSDBA default character set utf8;
create table p (id int not null primary key, d int);
create table c (id int not null primary key, pid int not null references p(id), d int, e int, nm varchar(20));
create table si (id int not null primary key, k int not null, kn int, nm varchar(20));
create table man (code_man int not null primary key, x int);
create table tn (id int not null primary key, code_man int, dep int);
create index tn_dep_man on tn (dep, code_man);
commit;
set term ^;
execute block as declare i int = 0; begin
  while (i < 1000) do begin
    insert into p values (:i, :i);
    insert into man values (:i, mod(:i, 7));
    i = i + 1;
  end
  i = 0;
  while (i < 100000) do begin
    insert into c values (:i, mod(:i, 1000), mod(:i, 2000), mod(:i, 102), 'n' || mod(:i, 300));
    insert into tn values (:i, mod(:i, 1000), iif(mod(:i, 10) = 0, mod(:i, 5000) / 10, null));
    i = i + 1;
  end
  i = 0;
  while (i < 153) do begin insert into si values (:i, mod(:i, 51), mod(:i, 51), 'N' || mod(:i, 51)); i = i + 1; end
end^
set term ;^
commit;
create index si_k on si (k);
commit;
alter database add extended statistics;
commit;
alter database refresh statistics;
commit;
set explain on;
select 'B1' as tag, count(*) from c where upper(c.nm) not in (select si.nm from si);
select 'B2' as tag, count(*) from c where not exists (select 1 from p where p.id = c.pid and p.d > c.d);
select 'B3' as tag, count(*) from c where exists (select 1 from p where p.id = c.pid and p.d > c.d);
select 'B4' as tag, count(*) from c left join p on p.id = c.pid and p.d > c.d where p.id is null;
select 'B5' as tag, count(*) from c where c.id between 1 and 19
  and not exists (select 1 from p where p.id = c.pid and p.d > c.d);
select 'B6' as tag, count(*) from c left join si on si.k = c.d where si.k is null;
select 'B7' as tag, count(*) from c join p on p.id = c.pid left join p p2 on p2.id = c.d;
select 'B8' as tag, count(*) from c join p on p.id = c.pid left join si on si.k = c.e;
select 'B9' as tag, count(*) from man m join tn on tn.code_man = m.code_man where tn.dep is not distinct from null;
select 'B10' as tag, count(*) from c where not exists (select 1 from si where si.k = c.d and si.id <> c.e);
select 'B11' as tag, count(*) from c where exists (select 1 from si where si.k = c.d and si.id <> c.e);
select 'B12' as tag, count(*) from c left join si on si.k = c.d and si.id <> c.e where si.k is null;
set explain off;
commit;

create database 'tstrv8s' user SYSDBA default character set utf8;
create table t (id int not null, v int, pad varchar(40));
create table o (k int not null primary key);
commit;
set term ^;
execute block as declare i int = 0; begin
  while (i < 400000) do begin
    insert into t values (:i, :i / 3, uuid_to_char(gen_uuid()));
    i = i + 1;
  end
  i = 0;
  while (i < 140000) do begin insert into o values (:i); i = i + 1; end
end^
set term ;^
commit;
alter database add extended statistics;
commit;
alter database refresh statistics sample;
commit;
set explain on;
select 'C1' as tag, count(*) from t where id > 399899;
select 'C2' as tag, count(*) from o where exists (select 1 from t where t.v = o.k and t.v > 133303);
select 'C3' as tag, count(*) from t where v < 30;
set explain off;
alter database refresh statistics full;
commit;
set explain on;
select 'C4' as tag, count(*) from o where exists (select 1 from t where t.v = o.k and t.v > 133303);
select 'C5' as tag, count(*) from o where exists (select 1 from t where t.v = o.k and t.v >= 133500);
set explain off;
