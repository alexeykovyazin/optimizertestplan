-- Test 121: the review of the expression distributions (the notes 4.120 - 4.122), the fixes of the
-- note 4.123.
--
-- T has 1100 rows. The year of BYDATE: 2019 - 100 rows, 2020 - 800, 2021 - 50, 2022 - 50, NULL - 100.
-- The expression indexes: EX_T_YEAR and its descending twin on extract(year from bydate), EX_T_UP on
-- upper(name). The alias "tstrv22" has ExtendedStatistics = true and ShowExplainCardinality = true.
--
-- Every case prints its tag and the fact (COUNT); the estimate is a "rows=" of the explained plan above
-- the result. show121.py in results/expression_stats_review_1215 prints the tag, the fact and the
-- estimate, and fails when a fact or an estimate is wrong.
--
-- The cases (the value of the build before the fixes is in brackets):
--   R1 - a wrong result: "extract(year from bydate) starting with '20'" over the index of a number.
--        The fact is 1000 rows (0 rows: the prefix was converted into the number 20 and looked up
--        in the index). The same defect is in Firebird 5.0.4;
--   R2 - a control: the prefix '2019', 100 rows;
--   R3 - a control: STARTING WITH over the index of a string keeps its index scan, 220 rows;
--   F1 - a control: the equality with the frequent value, the estimate is 800;
--   F2 - a control: the range "> 2020", the estimate is 100;
--   F3 - a control: "upper(name) like 'A%'", the estimate is 220;
--   F4 - LIKE over an expression with a number result: the pattern literal is not read as a string,
--        the estimate is the former constant (550), the fact is 800;
--   G1 - the number of groups with the inclusive bound ">= 2020": 3 (5);
--   G2 - the number of groups with the expression on the right "2019 < ...": 3 (4);
--   S1 - the index EX_T_YEAR is dropped and created again with another expression (the weekday) and
--        the statistics are not refreshed. The row of the old expression must not be used. The fact
--        is 143 rows, the estimate comes from the index statistics, 138 (1 row: the value 3 was looked
--        up in the distribution of the years);
--   S2 - the same state, the range "> 2": the fact is 572. Only the fact is checked: the estimate
--        is the one of the build before the note 4.120 (174; it was 1000 with the old distribution);
--   S3 - after the refresh of the statistics the new distribution is used: 143.
set bail on;
create database 'tstrv22' user SYSDBA default character set utf8;
create table t (id int not null primary key, bydate date, name varchar(40));
commit;
set term ^;
execute block as
declare i int = 0;
declare y int;
begin
  while (i < 1100) do
  begin
    y = case when i < 100 then 2019 when i < 900 then 2020 when i < 950 then 2021 when i < 1000 then 2022 else null end;
    insert into t values (:i,
      case when :y is null then null else dateadd(mod(:i, 300) day to cast(:y || '-01-01' as date)) end,
      case mod(:i, 10) when 0 then 'Alpha' when 1 then 'alpha' else 'Name' || mod(:i, 97) end);
    i = i + 1;
  end
end^
set term ;^
commit;
create index ex_t_year on t computed by (extract(year from bydate));
create descending index ex_t_year_desc on t computed by (extract(year from bydate));
create index ex_t_up on t computed by (upper(name));
commit;
alter database add extended statistics;
commit;
alter database refresh statistics;
commit;

set explain on;
select 'R1' as tag, count(*) from t where extract(year from bydate) starting with '20';
select 'R2' as tag, count(*) from t where extract(year from bydate) starting with '2019';
select 'R3' as tag, count(*) from t where upper(name) starting with 'AL';
select 'F1' as tag, count(*) from t where extract(year from bydate) = 2020;
select 'F2' as tag, count(*) from t where extract(year from bydate) > 2020;
select 'F3' as tag, count(*) from t where upper(name) like 'A%';
select 'F4' as tag, count(*) from t where extract(year from bydate) like '2020';
select 'G1' as tag, count(*) from (select extract(year from bydate) y, count(*) c from t
  where extract(year from bydate) >= 2020 group by 1);
select 'G2' as tag, count(*) from (select extract(year from bydate) y, count(*) c from t
  where 2019 < extract(year from bydate) group by 1);
set explain off;
commit;

drop index ex_t_year;
drop index ex_t_year_desc;
commit;
create index ex_t_year on t computed by (extract(weekday from bydate));
commit;

set explain on;
select 'S1' as tag, count(*) from t where extract(weekday from bydate) = 3;
select 'S2' as tag, count(*) from t where extract(weekday from bydate) > 2;
set explain off;
alter database refresh statistics for table t;
commit;
set explain on;
select 'S3' as tag, count(*) from t where extract(weekday from bydate) = 3;
set explain off;
commit;
drop database;
