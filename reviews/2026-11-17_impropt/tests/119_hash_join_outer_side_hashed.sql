-- Test 119: the hash left join that hashes its outer (preserved) side (the note 4.118).
--
--   select ... from s left join b on b.sk = s.k
--
-- S has 1000 rows, B has 100000 rows and no index on SK: the join is a hash join. The usual hash
-- left join stores and hashes B and reads S row by row. When the outer side is at least 4 times
-- smaller than the inner one by the estimates, and its stored records do not make the join move
-- more bytes, the join stores and hashes the outer side and reads B once, row by row; the rows of
-- S without a match come last. The plan shows "outer side hashed".
-- The parameter HashJoinOuterSide = false turns the method off.
--
-- The data: S.K = S.ID for ID < 900 and NULL for the other 100 rows, S.FLAG = mod(ID, 2).
-- B.SK = mod(ID, 1200) for ID < 99000 and NULL for the other 1000 rows, B.V = mod(ID, 7).
-- The keys 900..1199 of B have no row in S. The expected numbers are counted by a model of the
-- data (results/hash_outer_side_1215/model.py); show119.py checks them and the method of the plan.
--
-- The cases ("hashed": the plan must show the method; "usual": it must not):
--   H1  - the plain join: 74500 rows, 74400 matches (hashed);
--   H2  - a condition of ON over the outer side alone, the rows that fail it have no match (hashed);
--   H3  - a condition of ON over both sides besides the key (hashed);
--   H4  - WHERE b.id IS NULL above the join: the rows without a match only (hashed);
--   H5  - a filter of the outer side (hashed);
--   H6  - FIRST 100 ... ORDER BY s.id: the order of the outer side is needed (the result is checked);
--   H7  - two left joins in a chain (hashed);
--   H8  - an empty outer side: no row (hashed);
--   H9  - no row of the inner side passes ON: every row of S comes with the NULLs (hashed);
--   H10 - COUNT(*) only: B is a counted stream, the join works the usual way (usual);
--   H11 - the key by IS NOT DISTINCT FROM: the NULL keys match each other (hashed);
--   H12 - the join inside a correlated subquery: it is opened three times (hashed);
--   H13 - the outer side SW has 2000 rows of 8000 bytes (a VARCHAR(2000) column is read; K = ID
--         for ID < 100, NULL for the others): storing them moves more bytes than storing B (usual).
set bail on;
create database 'tstrv20' user SYSDBA default character set utf8;
create table s (id int not null primary key, k int, flag int);
create table b (id int not null primary key, sk int, v int);
create table sw (id int not null primary key, k int, pad varchar(2000));
commit;
set term ^;
execute block as declare i int = 0; begin
  while (i < 1000) do begin
    insert into s values (:i, iif(:i < 900, :i, null), mod(:i, 2));
    i = i + 1;
  end
  i = 0;
  while (i < 2000) do begin
    insert into sw values (:i, iif(:i < 100, :i, null), rpad('', 1000, 'x'));
    i = i + 1;
  end
  i = 0;
  while (i < 100000) do begin
    insert into b values (:i, iif(:i < 99000, mod(:i, 1200), null), mod(:i, 7));
    i = i + 1;
  end
end^
set term ;^
commit;

set explain on;
select 'H1' as tag, count(*), count(b.id), sum(coalesce(b.v, 0) + s.flag)
  from s left join b on b.sk = s.k;
select 'H2' as tag, count(*), count(b.id), sum(coalesce(b.v, 0) + s.flag)
  from s left join b on b.sk = s.k and s.flag = 0;
select 'H3' as tag, count(*), count(b.id), sum(coalesce(b.v, 0) + s.flag)
  from s left join b on b.sk = s.k and b.v < s.flag + 3;
select 'H4' as tag, count(*), sum(s.flag)
  from s left join b on b.sk = s.k where b.id is null;
select 'H5' as tag, count(*), count(b.id), sum(coalesce(b.v, 0) + s.flag)
  from s left join b on b.sk = s.k where s.id < 10;
select 'H6' as tag, count(*), sum(id)
  from (select first 100 s.id from s left join b on b.sk = s.k order by s.id);
select 'H7' as tag, count(*), sum(coalesce(b1.v, 0) + coalesce(b2.v, 0) + s.flag)
  from s left join b b1 on b1.sk = s.k left join b b2 on b2.sk = s.k and b2.id < 2400
  where s.id < 5;
select 'H8' as tag, count(*), count(b.id), sum(coalesce(b.v, 0) + s.flag)
  from s left join b on b.sk = s.k where s.id < 0;
select 'H9' as tag, count(*), count(b.id), sum(coalesce(b.v, 0) + s.flag)
  from s left join b on b.sk = s.k and b.id < 0;
select 'H10' as tag, count(*)
  from s left join b on b.sk = s.k;
select 'H11' as tag, count(*), count(b.id), sum(coalesce(b.v, 0) + s.flag)
  from s left join b on b.sk is not distinct from s.k;
select 'H12' as tag, sum(c)
  from (select (select sum(coalesce(b.v, 0) + s.flag + t.n) from s left join b on b.sk = s.k
                where s.id < t.n) c
        from (select 3 n from rdb$database union all select 7 from rdb$database
              union all select 3 from rdb$database) t);
select 'H13' as tag, count(*), sum(char_length(sw.pad) + coalesce(b.v, 0))
  from sw left join b on b.sk = sw.k;
set explain off;
commit;
drop database;
