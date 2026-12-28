-- Test 129: the review of the notes 4.159 and 4.160 (REVIEW-commits-2026-12-28.md), the fixes of the note 4.161.
-- A table expression - a derived table or a view with a union, an aggregate or a window - is joined to a table, a
-- condition of WHERE reads the columns of the expression alone (a local condition).
-- A has 20 000 rows, ID = K = 1..20000, C1 = C2 = C3 = C4 = mod(ID, 20). B and C have 20 000 rows each: K = ID,
-- M = mod(ID, 10), V = mod(ID, 1000) with an index, S = 'S' || mod(ID, 100).
-- E01 - E04 (defect 1): the estimate of a condition over a union. The condition is applied in the branches of the
--   union and once more above it, its share was counted twice. Expected: the Filter above the Union has the rows
--   of the Union, no additional share. E01: V = 13, fact 40. E02: V in (1, 2, 3, 7), fact 160. E03: M = 3 and
--   V = 13, fact 40. E04: the same union without a join, V = 13, fact 40.
-- E05: the control, a condition the branches cannot take (a substring): the share is counted above the union.
-- N01 - N03 (defect 2): the leading side is estimated as 1 row, 1 000 rows come. The nested loops ran the whole
--   expression for every row. Expected: Hash Join, no Nested Loop Join over the Union or the Aggregate; the word
--   is printed by the plan. N01: a union, N02: an aggregate with a key without an index, N03: an aggregate by K.
-- K01 - K04 (defect 4): an aggregate over two left joins, the sides of the joins are counted (the word "counted
--   streams" in the plan). A condition from above on a grouping column went into the aggregate and turned the
--   counting off. E1 has 25 000 rows, F1 and H1 have 10 rows for each of the first
--   2 000 of them. K01: no condition, the control.
--   K02: a condition. K03: a condition of a join. K04: a condition on an aggregate stays above. Expected:
--   "counted streams" in all the four plans.
-- R01 - R12: the rows. The expected numbers are the ones of TableExpressionJoinByCost = false and
--   OuterJoinConversion = false: 40 380520, 160 1520520, 666 6663330, 20 190260, 2000 19996000, 666 6663330,
--   204 40380, 224 41340, 201 40200, 39 2092, 189 28673, 288 43374. R13 - R15, the forms K02 - K04:
--   15000 774320, 15000 774320, 880 626790.
-- Results (2026-12-28, Windows x64 Release, embedded):
--   case   fact    0fe9f4c0d8 (before 4.160)   5318b8d803 (4.160)          v5.0-impr-opt-review18
--   E01    40      4186 (not pushed)           4.1                         41.86
--   E02    160     16744                       65                          167.44
--   N01    -       hash join, 0.03 s           nested loops, 10.6 s        hash join, 0.03 s
--   N02    -       hash join, 0.01 s           nested loops, 10.3 s        hash join, 0.02 s
--   N03    -       hash join, 0.01 s           nested loops, 6.6 s         hash join, 0.01 s
--   K02    -       no counted streams          no counted streams          counted streams
--   K03    -       counted streams             no counted streams          counted streams
--   R01 - R15: the expected rows on every build
-- Alias "tstrv28": ExtendedStatistics, ShowExplainCardinality, PredicateCorrelation, SubQueryConversion and
-- TableExpressionJoinByCost = true.
set bail off;
set names utf8;
create database 'tstrv28' user SYSDBA page_size 8192;
create table a (id int not null primary key, k int, x int, c1 int, c2 int, c3 int, c4 int);
create table b (id int not null primary key, k int, m int, v int, s varchar(20));
create table c (id int not null primary key, k int, m int, v int, s varchar(20));
create table e1 (id int not null primary key, g int);
create table f1 (id int not null primary key, k int, v int);
create table h1 (id int not null primary key, k int, v int);
create index b_v on b (v);
create index c_v on c (v);
commit;
set term ^;
execute block as declare i int = 1; begin
  while (i <= 20000) do begin
    insert into a values (:i, :i, mod(:i, 7), mod(:i, 20), mod(:i, 20), mod(:i, 20), mod(:i, 20));
    insert into b values (:i, :i, iif(mod(:i, 30) = 0, null, mod(:i, 10)), mod(:i, 1000), 'S' || mod(:i, 100));
    insert into c values (:i, :i, mod(:i, 10), mod(:i, 1000), iif(mod(:i, 7) = 0, null, 's' || mod(:i, 100)));
    i = i + 1;
  end
  i = 1;
  while (i <= 25000) do begin
    insert into e1 values (:i, mod(:i, 10));
    if (i <= 20000) then insert into f1 values (:i, mod(:i, 2000) + 1, mod(:i, 7));
    if (i <= 20000) then insert into h1 values (:i, mod(:i * 3, 2000) + 1, iif(mod(:i, 11) = 0, null, mod(:i, 13)));
    i = i + 1;
  end
end^
set term ;^
commit;
create view v_cnt (id, g, nf, sh) as select e.id, e.g, count(f.id), sum(h.v) from e1 e
  left join f1 f on f.k = e.id left join h1 h on h.k = e.id group by e.id, e.g;
create view v_un (k, m, v, s) as select k, m, v, s from b union all select k, m, v, s from c;
create view v_ag (k, m, n, v) as select k, m, count(*), max(v) from b group by k, m;
create view v_win (k, m, v, rn) as select k, m, v, row_number() over (partition by m order by id) from b;
create view v_wco (k, z, rn) as select k, coalesce(m, 5), row_number() over (partition by m order by id) from b;
commit;
set statistics index b_v;
set statistics index c_v;
commit;
set planonly on;
set explain on;
select 'E01', count(*), sum(a.id) from a join v_un t on t.k = a.k where t.v = 13;
select 'E02', count(*), sum(a.id) from a join v_un t on t.k = a.k where t.v in (1, 2, 3, 7);
select 'E03', count(*), sum(a.id) from a join v_un t on t.k = a.k where t.m = 3 and t.v = 13;
select 'E04', count(*) from v_un t where t.v = 13;
select 'E05', count(*), sum(a.id) from a join v_un t on t.k = a.k where substring(t.s from 1 for 2) = 'S1';
select 'N01', count(*), sum(t.v) from a
  join a a2 on a2.id = a.id and a2.c1 = 3 and a2.c2 = 3
  join a a3 on a3.id = a.id and a3.c1 = 3 and a3.c3 = 3
  join a a4 on a4.id = a.id and a4.c4 = 3 and a4.c2 = 3
  join (select k, v from b union all select k, v from c) t on t.k = a.k
where a.c1 = 3 and a.c4 = 3;
select 'N02', count(*), sum(t.n) from a
  join a a2 on a2.id = a.id and a2.c1 = 3 and a2.c2 = 3
  join a a3 on a3.id = a.id and a3.c1 = 3 and a3.c3 = 3
  join a a4 on a4.id = a.id and a4.c4 = 3 and a4.c2 = 3
  join (select k + 0 k, max(v) n from b group by 1) t on t.k = a.k
where a.c1 = 3 and a.c4 = 3;
select 'N03', count(*), sum(t.n) from a
  join a a2 on a2.id = a.id and a2.c1 = 3 and a2.c2 = 3
  join a a3 on a3.id = a.id and a3.c1 = 3 and a3.c3 = 3
  join a a4 on a4.id = a.id and a4.c4 = 3 and a4.c2 = 3
  join (select k, max(v) n from b group by k) t on t.k = a.k
where a.c1 = 3 and a.c4 = 3;
set planonly off;
select 'K01', count(*), sum(t.nf), sum(t.sh) from v_cnt t;
select 'K02', count(*), sum(t.nf), sum(t.sh) from v_cnt t where t.g > 3;
select 'K03', count(*), sum(t.nf), sum(t.sh) from e1 e join v_cnt t on t.id = e.id where t.g > 3;
select 'K04', count(*), sum(t.nf), sum(t.sh) from v_cnt t where t.sh > 550;
set explain off;
set plan off;
set term ^;
create procedure rows_of_forms returns (form varchar(4), n int, s bigint) as
declare p int = 13;
declare q varchar(20) = 'S1';
begin
  form = 'R01'; select count(*), sum(a.id) from a join v_un t on t.k = a.k where t.v = 13 into n, s; suspend;
  form = 'R02'; select count(*), sum(a.id) from a join v_un t on t.k = a.k where t.v in (1, 2, 3, 7) into n, s; suspend;
  form = 'R03'; select count(*), sum(a.id) from a join v_un t on t.k = a.k where t.m is null into n, s; suspend;
  form = 'R04'; select count(*), sum(a.id) from a join v_un t on t.k = a.k where t.v = :p and t.s like :q || '%' into n, s; suspend;
  form = 'R05'; select count(*), sum(a.id) from a join v_ag t on t.k = a.k where t.m = 3 and t.n > 0 into n, s; suspend;
  form = 'R06'; select count(*), sum(a.id) from a join v_ag t on t.k = a.k where t.m is null into n, s; suspend;
  form = 'R07'; select count(*), sum(a.id) from a left join v_un t on t.k = a.k and t.v < 100 where a.id <= 300 and t.m is null into n, s; suspend;
  form = 'R08'; select count(*), sum(a.id) from a left join (select k, m, v from b union all select k, m, v from c) t on t.k = a.k and t.v < 100 where a.id <= 300 and (t.m = 3 or t.m is null) into n, s; suspend;
  form = 'R09'; select count(*), sum(a.id) from a left join v_ag t on t.k = a.k and t.v < 100 where a.id <= 300 and coalesce(t.n, 0) = 0 into n, s; suspend;
  form = 'R10'; select count(*), sum(a.id) from a left join v_win t on t.k = a.k and a.x < 3 where a.id <= 300 and t.rn < 9 into n, s; suspend;
  form = 'R11'; select count(*), sum(a.id) from a left join v_wco t on t.k = a.k and a.x < 3 where a.id <= 300 and t.z = 5 into n, s; suspend;
  form = 'R12'; select count(*), sum(a.id) from a left join v_win t on t.k = a.k and a.x < 3 where a.id <= 300 and t.m is distinct from 3 into n, s; suspend;
  form = 'R13'; select count(*), sum(t.nf) + sum(t.sh) from v_cnt t where t.g > 3 into n, s; suspend;
  form = 'R14'; select count(*), sum(t.nf) + sum(t.sh) from e1 e join v_cnt t on t.id = e.id where t.g > 3 into n, s; suspend;
  form = 'R15'; select count(*), sum(t.nf) + sum(t.sh) from v_cnt t where t.sh > 550 into n, s; suspend;
end^
set term ;^
commit;
set heading off;
select p.* from rows_of_forms p;
commit;
