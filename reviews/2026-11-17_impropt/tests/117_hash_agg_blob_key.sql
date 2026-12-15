-- Test 117: a BLOB among the grouping keys keeps the sorted aggregation (the note 4.116).
--
--   select hash(txt), txt, count(*) from b group by 1, 2
--
-- The sorted aggregation compares the grouping values of the rows that follow one another, and it
-- compares a BLOB by its contents. HASH(txt) as the first key puts the rows of equal contents
-- together, so the query gives one group per contents. The hash aggregation took the blob id as the
-- key of its table: every row was a group, and the query returned every group many times. Found on
-- the queries ceb_9a, ceb_9b, ceb_10a of the IMDb suite (GROUP BY HASH(...), 2, 1 over MOVIE_INFO.INFO).
--
-- B has 2000 rows and 4 different contents of TXT. The alias "tstrv18" has no settings.
-- show117.py in results/agg_wrong_results_1215 checks the method in the plan and the result.
--
-- The cases (the result of the build before the change is in brackets):
--   B1 - GROUP BY HASH(txt), txt: 4 groups, 2000 rows; no "Hash Aggregate" (2000 groups);
--   B2 - GROUP BY g, txt, G is one value per contents: 4 groups; no "Hash Aggregate" (2000 groups);
--   B3 - GROUP BY id, txt, ID is the primary key: TXT depends on the key and is not a key of the
--        hash table, 2000 groups, "Hash Aggregate" stays (a control);
--   B4 - GROUP BY CAST(txt AS VARCHAR(20)): a text key, 4 groups, "Hash Aggregate" stays (a control).
set bail on;
create database 'tstrv18' user SYSDBA default character set utf8;
create table b (id int not null primary key, g int, txt blob sub_type text, val int);
commit;
set term ^;
execute block as declare i int = 0; begin
  while (i < 2000) do begin
    insert into b values (:i, mod(:i, 4), 'contents ' || mod(:i, 4), mod(:i, 7));
    i = i + 1;
  end
end^
set term ;^
commit;

set explain on;
select 'B1' as tag, count(*), sum(n), sum(sv) from (select hash(txt) h, txt t, count(*) n, sum(val) sv from b group by 1, 2);
select 'B2' as tag, count(*), sum(n), sum(sv) from (select g, txt t, count(*) n, sum(val) sv from b group by 1, 2);
select 'B3' as tag, count(*), sum(n), sum(sv) from (select id, txt t, count(*) n, sum(val) sv from b group by 1, 2);
select 'B4' as tag, count(*), sum(n), sum(sv) from (select cast(txt as varchar(20)) t, count(*) n, sum(val) sv from b group by 1);
set explain off;
commit;
drop database;
