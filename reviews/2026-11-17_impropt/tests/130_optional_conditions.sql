-- Test 130: optional conditions of the form (:P IS NULL OR T.F = :P), several of them for one table
-- (PLAN-optional-parameter-conditions.md, variant A, stages A1 and A2).
-- An index that serves one operand of an OR, when the other operand does not read the table, is a conditional
-- index: the table is read without it when the other operand is true. Before the change one such index was kept
-- for a table, and only when the table had no unconditional index. Now every one of them is kept as a conditional
-- node of the inversion; an index whose condition is true is left out when the stream is opened.
-- T has 100 000 rows: F1 = mod(ID * 7, 1000), F2 = mod(ID * 13, 100), F3 = mod(ID * 31, 10000), D = mod(ID, 365),
-- B = mod(ID, 2), each with an index. M has 1 000 rows, NAME is NULL for every tenth row.
-- Every case prints N and S (count and sum of ID) of the query and N0 and S0 of the control query: the same
-- conditions over expressions (F + 0), so the control uses no index. Expected: N = N0 and S = S0 in every row.
-- S1 (P01 - P08): three optional conditions, all the eight sets of the variables, one cursor opened eight times.
--   Expected plan: (T NATURAL, T INDEX (T_F1, T_F3, T_F2)) - the index of the first condition of the text,
--   then the others in the order of their selectivity.
-- S2 (R01 - R04): three optional conditions and D = 139. Expected plan: T INDEX (T_D, T_F3, T_F1, T_F2) - the
--   index of D first, the conditional ones in the order of their selectivity.
-- S3 (V01 - V08): other forms - a value flag, a range, a list, two conditions in one OR, IS NOT NULL.
-- S4 (W01 - W02): the condition is not NULL and the compared variable is NULL: no rows.
-- S5 (C01): the conditions read an outer stream.
-- S6 (X01 - X02): explicit plans with two conditional indexes; both indexes stay in the plan.
-- S7 (B01 - B02): the index of B has two values. With D = 139 it is not added (B01). Alone it is the only
--   conditional index and it stays, as before the change (B02).
-- S8 (J01 - J04): LEFT JOIN with the conditions in ON, and a join with the conditions in WHERE.
-- S9 (F01 - F02): five optional conditions, all set and all NULL.
-- S10 (N01 - N02): a navigation by the index of D with conditional indexes.
-- Results (2026-12-29, Windows x64 Release, embedded; base = v5.0-impr-opt d941c6030d, prototype = branch
-- feature/conditional-indexes e3717e0212; the same on Linux, Ubuntu 24.04, gcc 13). N = N0 and S = S0 in every
-- row on both builds, the rows of the two builds are equal. The plans:
--   case        base                                  prototype
--   S1          (T NATURAL, T INDEX (T_F1))           (T NATURAL, T INDEX (T_F1, T_F3, T_F2))
--   S2          T INDEX (T_D)                         T INDEX (T_D, T_F3, T_F1, T_F2)
--   S3 V01-V03  (T NATURAL, T INDEX (T_F1))           (T NATURAL, T INDEX (T_F1, T_F2))
--   S3 V04-V06  (T NATURAL, T INDEX (T_F1))           (T NATURAL, T INDEX (T_F1, T_F3))
--   S5          T INDEX (T_D)                         T INDEX (T_D, T_F1, T_F2)
--   S6 X01      (T NATURAL, T INDEX (T_F1))           (T NATURAL, T INDEX (T_F1, T_F2))
--   S6 X02      T INDEX (T_D)                         T INDEX (T_D, T_F3)
--   S7 B01      T INDEX (T_D)                         T INDEX (T_D)
--   S7 B02      (T NATURAL, T INDEX (T_B))            (T NATURAL, T INDEX (T_B))
--   S8 J01-J02  HASH (M NATURAL, T NATURAL, T INDEX (T_F3))            ... T INDEX (T_F3, T_F2))
--   S8 J03-J04  JOIN (T NATURAL, T INDEX (T_F3), M INDEX (PK))         ... T INDEX (T_F3, T_F2), M INDEX (PK))
--   S9          (T NATURAL, T INDEX (T_F1))           (T NATURAL, T INDEX (T_F1, T_F3, T_D, T_F2, T_B))
--   S10         SORT (T INDEX (T_D))                  SORT (T INDEX (T_D, T_F3, T_F1))
-- Fetches of one execution with DSQL parameters (the same data with 300 000 rows, F1 = 5, F2 = 5, F3 = 155, D = 7):
--   parameters set          base       prototype
--   F1                      604        604
--   F2                      311 218    5 809
--   F3                      311 218    63
--   F1, F3                  604        7
--   F2, F3                  311 218    8
--   none                    311 218    311 219
--   D, F3 (D is required)   1 647      7
--   D, F2 (D is required)   1 647      86
-- S11, row estimates of the filter (base -> prototype; an optional condition has the selectivity (1 + s) / 2,
-- s = the selectivity of its index or of its second operand; before: 0.5):
--   three optional conditions                    12 532.53 -> 12 659.12 (of 50 130.13)
--   D = ? and three optional conditions          34.30 -> 34.68 (of 274.41)
--   D = ? and (? is null or B = ?)               137.21 -> 205.81 (of 274.41; the index of B has two values)
--   (? is null or F2 + 0 = ?), no index          5 008.01 -> 5 508.81 (of 100 160.10)
-- Alias "tst130oc": ShowExplainCardinality = true (for S11), the other settings are the defaults.
set bail off;
set names utf8;
create database 'tst130oc' user SYSDBA page_size 8192;
create table m (id int not null primary key, name varchar(30));
create table t (id int not null primary key, f1 int, f2 int, f3 int, d int, b int, pad varchar(60));
create table masks (code varchar(4) not null primary key, p1 int, p2 int, p3 int, p4 int, p5 int);
commit;
set term ^;
execute block as declare i int = 0; begin
  while (i < 1000) do begin
    insert into m values (:i, iif(mod(:i, 10) = 0, null, 'name ' || :i));
    i = i + 1;
  end
  i = 0;
  while (i < 100000) do begin
    insert into t values (:i, mod(:i * 7, 1000), mod(:i * 13, 100), mod(:i * 31, 10000), mod(:i, 365),
      mod(:i, 2), rpad('x', 60, 'y'));
    i = i + 1;
  end
end^
set term ;^
commit;
create index t_f1 on t (f1);
create index t_f2 on t (f2);
create index t_f3 on t (f3);
create index t_d on t (d);
create index t_b on t (b);
commit;
insert into masks values ('P01', null, null, null, null, null);
insert into masks values ('P02', 638, null, null, null, null);
insert into masks values ('P03', null, 42, null, null, null);
insert into masks values ('P04', null, null, 8254, null, null);
insert into masks values ('P05', 638, 42, null, null, null);
insert into masks values ('P06', 638, null, 8254, null, null);
insert into masks values ('P07', null, 42, 8254, null, null);
insert into masks values ('P08', 638, 42, 8254, null, null);
commit;
set plan on;
set list off;

-- S1
set term ^;
execute block returns (code varchar(4), n int, s bigint, n0 int, s0 bigint) as
  declare p1 int; declare p2 int; declare p3 int;
begin
  for select code, p1, p2, p3 from masks order by code into :code, :p1, :p2, :p3 do
  begin
    select count(*), sum(id) from t
      where (:p1 is null or f1 = :p1) and (:p2 is null or f2 = :p2) and (:p3 is null or f3 = :p3)
      into :n, :s;
    select count(*), sum(id) from t
      where (:p1 is null or f1 + 0 = :p1) and (:p2 is null or f2 + 0 = :p2) and (:p3 is null or f3 + 0 = :p3)
      into :n0, :s0;
    suspend;
  end
end^

-- S2
execute block returns (code varchar(4), n int, s bigint, n0 int, s0 bigint) as
  declare p1 int; declare p2 int; declare p3 int; declare pd int = 139;
begin
  for select replace(code, 'P', 'R'), p1, p2, p3 from masks where code in ('P01', 'P02', 'P04', 'P08') order by code
    into :code, :p1, :p2, :p3 do
  begin
    select count(*), sum(id) from t
      where d = :pd and (:p1 is null or f1 = :p1) and (:p2 is null or f2 = :p2) and (:p3 is null or f3 = :p3)
      into :n, :s;
    select count(*), sum(id) from t
      where d + 0 = :pd and (:p1 is null or f1 + 0 = :p1) and (:p2 is null or f2 + 0 = :p2)
        and (:p3 is null or f3 + 0 = :p3)
      into :n0, :s0;
    suspend;
  end
end^

-- S3
execute block returns (code varchar(4), n int, s bigint, n0 int, s0 bigint) as
  declare flag int; declare p1 int; declare p2 int; declare p3 int;
begin
  -- a value flag and a range
  code = 'V01'; flag = 0; p1 = 638; p2 = 90;
  select count(*), sum(id) from t where (:flag = 0 or f1 = :p1) and (:p2 is null or f2 >= :p2) into :n, :s;
  select count(*), sum(id) from t where (:flag = 0 or f1 + 0 = :p1) and (:p2 is null or f2 + 0 >= :p2) into :n0, :s0;
  suspend;
  code = 'V02'; flag = 1; p1 = 638; p2 = null;
  select count(*), sum(id) from t where (:flag = 0 or f1 = :p1) and (:p2 is null or f2 >= :p2) into :n, :s;
  select count(*), sum(id) from t where (:flag = 0 or f1 + 0 = :p1) and (:p2 is null or f2 + 0 >= :p2) into :n0, :s0;
  suspend;
  code = 'V03'; flag = 1; p1 = 638; p2 = 40;
  select count(*), sum(id) from t where (:flag = 0 or f1 = :p1) and (:p2 is null or f2 >= :p2) into :n, :s;
  select count(*), sum(id) from t where (:flag = 0 or f1 + 0 = :p1) and (:p2 is null or f2 + 0 >= :p2) into :n0, :s0;
  suspend;
  -- a list and two conditions in one OR
  code = 'V04'; p1 = 638; p2 = null; p3 = 8254;
  select count(*), sum(id) from t
    where (:p1 is null or f1 in (:p1, :p1 + 1)) and (:p2 is null or :p3 is null or f3 = :p3) into :n, :s;
  select count(*), sum(id) from t
    where (:p1 is null or f1 + 0 in (:p1, :p1 + 1)) and (:p2 is null or :p3 is null or f3 + 0 = :p3) into :n0, :s0;
  suspend;
  code = 'V05'; p1 = null; p2 = 1; p3 = 8254;
  select count(*), sum(id) from t
    where (:p1 is null or f1 in (:p1, :p1 + 1)) and (:p2 is null or :p3 is null or f3 = :p3) into :n, :s;
  select count(*), sum(id) from t
    where (:p1 is null or f1 + 0 in (:p1, :p1 + 1)) and (:p2 is null or :p3 is null or f3 + 0 = :p3) into :n0, :s0;
  suspend;
  code = 'V06'; p1 = 638; p2 = 1; p3 = 8254;
  select count(*), sum(id) from t
    where (:p1 is null or f1 in (:p1, :p1 + 1)) and (:p2 is null or :p3 is null or f3 = :p3) into :n, :s;
  select count(*), sum(id) from t
    where (:p1 is null or f1 + 0 in (:p1, :p1 + 1)) and (:p2 is null or :p3 is null or f3 + 0 = :p3) into :n0, :s0;
  suspend;
  -- IS NOT NULL
  code = 'V07'; p1 = 638; p2 = 42;
  select count(*), sum(id) from t
    where ((:p1 is not null and f1 = :p1) or :p1 is null) and ((:p2 is not null and f2 = :p2) or :p2 is null)
    into :n, :s;
  select count(*), sum(id) from t
    where ((:p1 is not null and f1 + 0 = :p1) or :p1 is null)
      and ((:p2 is not null and f2 + 0 = :p2) or :p2 is null)
    into :n0, :s0;
  suspend;
  code = 'V08'; p1 = null; p2 = 42;
  select count(*), sum(id) from t
    where ((:p1 is not null and f1 = :p1) or :p1 is null) and ((:p2 is not null and f2 = :p2) or :p2 is null)
    into :n, :s;
  select count(*), sum(id) from t
    where ((:p1 is not null and f1 + 0 = :p1) or :p1 is null)
      and ((:p2 is not null and f2 + 0 = :p2) or :p2 is null)
    into :n0, :s0;
  suspend;
end^

-- S4
execute block returns (code varchar(4), n int, s bigint, n0 int, s0 bigint) as
  declare a1 int; declare v1 int; declare a2 int; declare v2 int;
begin
  code = 'W01'; a1 = 1; v1 = null; a2 = null; v2 = 5;
  select count(*), sum(id) from t where (:a1 is null or f1 = :v1) and (:a2 is null or f2 = :v2) into :n, :s;
  select count(*), sum(id) from t where (:a1 is null or f1 + 0 = :v1) and (:a2 is null or f2 + 0 = :v2)
    into :n0, :s0;
  suspend;
  code = 'W02'; a1 = null; v1 = null; a2 = 1; v2 = null;
  select count(*), sum(id) from t where (:a1 is null or f1 = :v1) and (:a2 is null or f2 = :v2) into :n, :s;
  select count(*), sum(id) from t where (:a1 is null or f1 + 0 = :v1) and (:a2 is null or f2 + 0 = :v2)
    into :n0, :s0;
  suspend;
end^
set term ;^

-- S5
select 'C01' code, count(*) n, sum(m.id) s from m
  where exists (select 1 from t where (m.name is null or t.f1 = m.id) and (m.id < 500 or t.f2 = mod(m.id, 100))
    and t.d = 139);
select 'C01' code, count(*) n0, sum(m.id) s0 from m
  where exists (select 1 from t where (m.name is null or t.f1 + 0 = m.id)
    and (m.id < 500 or t.f2 + 0 = mod(m.id, 100)) and t.d + 0 = 139);

-- S6
set term ^;
execute block returns (code varchar(4), n int, s bigint) as
  declare p1 int = 638; declare p2 int = 42; declare p3 int = 8254; declare pd int = 139;
begin
  code = 'X01';
  select count(*), sum(id) from t where (:p1 is null or f1 = :p1) and (:p2 is null or f2 = :p2)
    plan (t index (t_f1, t_f2)) into :n, :s;
  suspend;
  code = 'X02';
  select count(*), sum(id) from t where d = :pd and (:p3 is null or f3 = :p3)
    plan (t index (t_d, t_f3)) into :n, :s;
  suspend;
end^

-- S7
execute block returns (code varchar(4), n int, s bigint, n0 int, s0 bigint) as
  declare pb int = 0; declare pd int = 139;
begin
  code = 'B01';
  select count(*), sum(id) from t where d = :pd and (:pb is null or b = :pb) into :n, :s;
  select count(*), sum(id) from t where d + 0 = :pd and (:pb is null or b + 0 = :pb) into :n0, :s0;
  suspend;
  code = 'B02';
  select count(*), sum(id) from t where (:pb is null or b = :pb) into :n, :s;
  select count(*), sum(id) from t where (:pb is null or b + 0 = :pb) into :n0, :s0;
  suspend;
end^

-- S8
execute block returns (code varchar(4), n int, s bigint, n0 int, s0 bigint) as
  declare p1 int; declare p3 int;
begin
  code = 'J01'; p1 = null; p3 = 8254;
  select count(*), sum(t.id) from m left join t on t.f1 = m.id and (:p3 is null or t.f3 = :p3)
    and (:p1 is null or t.f2 = :p1) into :n, :s;
  select count(*), sum(t.id) from m left join t on t.f1 + 0 = m.id and (:p3 is null or t.f3 + 0 = :p3)
    and (:p1 is null or t.f2 + 0 = :p1) into :n0, :s0;
  suspend;
  code = 'J02'; p1 = 42; p3 = 8254;
  select count(*), sum(t.id) from m left join t on t.f1 = m.id and (:p3 is null or t.f3 = :p3)
    and (:p1 is null or t.f2 = :p1) into :n, :s;
  select count(*), sum(t.id) from m left join t on t.f1 + 0 = m.id and (:p3 is null or t.f3 + 0 = :p3)
    and (:p1 is null or t.f2 + 0 = :p1) into :n0, :s0;
  suspend;
  code = 'J03'; p1 = 42; p3 = null;
  select count(*), sum(t.id) from m join t on t.f1 = m.id
    where (:p3 is null or t.f3 = :p3) and (:p1 is null or t.f2 = :p1) and (:p1 is null or m.id >= :p1)
    into :n, :s;
  select count(*), sum(t.id) from m join t on t.f1 + 0 = m.id
    where (:p3 is null or t.f3 + 0 = :p3) and (:p1 is null or t.f2 + 0 = :p1) and (:p1 is null or m.id + 0 >= :p1)
    into :n0, :s0;
  suspend;
  code = 'J04'; p1 = 42; p3 = 8254;
  select count(*), sum(t.id) from m join t on t.f1 = m.id
    where (:p3 is null or t.f3 = :p3) and (:p1 is null or t.f2 = :p1) and (:p1 is null or m.id >= :p1)
    into :n, :s;
  select count(*), sum(t.id) from m join t on t.f1 + 0 = m.id
    where (:p3 is null or t.f3 + 0 = :p3) and (:p1 is null or t.f2 + 0 = :p1) and (:p1 is null or m.id + 0 >= :p1)
    into :n0, :s0;
  suspend;
end^

-- S9
execute block returns (code varchar(4), n int, s bigint, n0 int, s0 bigint) as
  declare p1 int; declare p2 int; declare p3 int; declare p4 int; declare p5 int;
begin
  code = 'F01'; p1 = 638; p2 = 42; p3 = 8254; p4 = 139; p5 = 0;
  select count(*), sum(id) from t
    where (:p1 is null or f1 = :p1) and (:p2 is null or f2 = :p2) and (:p3 is null or f3 = :p3)
      and (:p4 is null or d = :p4) and (:p5 is null or b = :p5) into :n, :s;
  select count(*), sum(id) from t
    where (:p1 is null or f1 + 0 = :p1) and (:p2 is null or f2 + 0 = :p2) and (:p3 is null or f3 + 0 = :p3)
      and (:p4 is null or d + 0 = :p4) and (:p5 is null or b + 0 = :p5) into :n0, :s0;
  suspend;
  code = 'F02'; p1 = null; p2 = null; p3 = null; p4 = null; p5 = null;
  select count(*), sum(id) from t
    where (:p1 is null or f1 = :p1) and (:p2 is null or f2 = :p2) and (:p3 is null or f3 = :p3)
      and (:p4 is null or d = :p4) and (:p5 is null or b = :p5) into :n, :s;
  select count(*), sum(id) from t
    where (:p1 is null or f1 + 0 = :p1) and (:p2 is null or f2 + 0 = :p2) and (:p3 is null or f3 + 0 = :p3)
      and (:p4 is null or d + 0 = :p4) and (:p5 is null or b + 0 = :p5) into :n0, :s0;
  suspend;
end^

-- S10
execute block returns (code varchar(4), n int, s bigint) as
  declare p1 int; declare p3 int; declare i int;
begin
  code = 'N01'; p1 = 638; p3 = null; n = 0; s = 0;
  for select first 20 id from t where d >= 100 and (:p1 is null or f1 = :p1) and (:p3 is null or f3 = :p3)
    order by d, id into :i do
  begin
    n = n + 1; s = s + i;
  end
  suspend;
  code = 'N02'; p1 = null; p3 = null; n = 0; s = 0;
  for select first 20 id from t where d >= 100 and (:p1 is null or f1 = :p1) and (:p3 is null or f3 = :p3)
    order by d, id into :i do
  begin
    n = n + 1; s = s + i;
  end
  suspend;
end^
set term ;^

-- S11: the row estimates of the plans (stage A3). The estimate of an optional condition with the index
-- selectivity s is (1 + s) / 2 of the rows: the average of "all rows" and "the rows of the index".
set planonly on;
set explain on;
select count(*) from t where (cast(? as int) is null or f3 = ?);
select count(*) from t where (cast(? as int) is null or f1 = ?) and (cast(? as int) is null or f2 = ?)
  and (cast(? as int) is null or f3 = ?);
select count(*) from t where d = ? and (cast(? as int) is null or f1 = ?) and (cast(? as int) is null or f2 = ?)
  and (cast(? as int) is null or f3 = ?);
select count(*) from t where d = ? and (cast(? as int) is null or b = ?);
select count(*) from t where d + 0 = ? and (cast(? as int) is null or f2 + 0 = ?);
select count(*) from m join t on t.f1 = m.id where (cast(? as int) is null or t.f3 = ?)
  and (cast(? as int) is null or t.f2 = ?);
