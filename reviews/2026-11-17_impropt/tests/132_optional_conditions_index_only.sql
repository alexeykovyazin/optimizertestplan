-- Test 132: optional conditions of the form (:P IS NULL OR T.F = :P) with IndexOnlyScan = true
-- (PLAN-optional-parameter-conditions.md, variant A, section 4.6, item 11).
-- A retrieval that reads only the index gets no conditional index nodes: the index only scan decides by the
-- conditions of its own index, and the optional conditions stay filters. The test checks the results of the
-- queries that can read only an index, with every set of the variables.
-- T has 100 000 rows: F1 = mod(ID * 7, 1000), F2 = mod(ID * 13, 100), D = mod(ID, 365), each with an index,
-- and the index T_F1D on (F1, D).
-- Every case prints N and S of the query and N0 and S0 of the control query: the same conditions over
-- expressions (F + 0), so the control uses no index. Expected: N = N0 and S = S0 in every row.
-- I01 - I03: one optional condition, only F1 is read.
-- I04 - I07: required D = value and an optional range of D, only D is read.
-- I08 - I11: two optional conditions of F1, only F1 is read.
-- I12 - I15: required F1 = value and optional D = value, the index T_F1D has both columns.
-- I16 - I18: required D = value and optional F1 = value; the query reads ID, so the record is needed.
-- Results (2026-12-29, Windows x64 Release, embedded; base = v5.0-impr-opt d941c6030d, new = branch
-- feature/conditional-indexes e3717e0212): N = N0 and S = S0 in every row on both builds. Two plans differ:
--   I08 - I11   (T NATURAL, T INDEX (T_F1))    ->   (T NATURAL, T INDEX (T_F1, T_F1))
--   I16 - I18   T INDEX (T_D)                  ->   T INDEX (T_D, T_F1D)
-- Alias "tst132oi": IndexOnlyScan = true.
set bail off;
set names utf8;
create database 'tst132oi' user SYSDBA page_size 8192;
create table t (id int not null primary key, f1 int, f2 int, d int, pad varchar(60));
commit;
set term ^;
execute block as declare i int = 0; begin
  while (i < 100000) do begin
    insert into t values (:i, mod(:i * 7, 1000), mod(:i * 13, 100), mod(:i, 365), rpad('x', 60, 'y'));
    i = i + 1;
  end
end^
set term ;^
commit;
create index t_f1 on t (f1);
create index t_f2 on t (f2);
create index t_d on t (d);
create index t_f1d on t (f1, d);
commit;
set plan on;
set list off;
set term ^;

execute block returns (code varchar(4), n int, s bigint, n0 int, s0 bigint) as
  declare p1 int; declare p2 int; declare pd int; declare i int;
begin
  -- one optional condition, only F1 is read
  i = 1;
  while (i <= 3) do
  begin
    code = 'I0' || i;
    p1 = case i when 1 then null when 2 then 638 else 5000 end;
    select count(*), sum(f1) from t where (:p1 is null or f1 = :p1) into :n, :s;
    select count(*), sum(f1 + 0) from t where (:p1 is null or f1 + 0 = :p1) into :n0, :s0;
    suspend;
    i = i + 1;
  end

  -- required D and an optional range of D, only D is read
  i = 4;
  while (i <= 7) do
  begin
    code = 'I0' || i;
    pd = 139;
    p2 = case i when 4 then null when 5 then 100 when 6 then 139 else 200 end;
    select count(*), sum(d) from t where d = :pd and (:p2 is null or d >= :p2) into :n, :s;
    select count(*), sum(d + 0) from t where d + 0 = :pd and (:p2 is null or d + 0 >= :p2) into :n0, :s0;
    suspend;
    i = i + 1;
  end

  -- two optional conditions of F1, only F1 is read
  i = 8;
  while (i <= 11) do
  begin
    code = 'I' || lpad(i, 2, '0');
    p1 = case i when 8 then null when 9 then 638 when 10 then null else 638 end;
    p2 = case i when 8 then null when 9 then null when 10 then 990 else 700 end;
    select count(*), sum(f1) from t where (:p1 is null or f1 = :p1) and (:p2 is null or f1 >= :p2) into :n, :s;
    select count(*), sum(f1 + 0) from t where (:p1 is null or f1 + 0 = :p1) and (:p2 is null or f1 + 0 >= :p2)
      into :n0, :s0;
    suspend;
    i = i + 1;
  end

  -- required F1 and optional D, the index T_F1D has both columns
  i = 12;
  while (i <= 15) do
  begin
    code = 'I' || i;
    p1 = 638;
    pd = case i when 12 then null when 13 then 139 when 14 then 3 else 1000 end;
    select count(*), sum(d) from t where f1 = :p1 and (:pd is null or d = :pd) into :n, :s;
    select count(*), sum(d + 0) from t where f1 + 0 = :p1 and (:pd is null or d + 0 = :pd) into :n0, :s0;
    suspend;
    i = i + 1;
  end

  -- required D and optional F1, the record is needed
  i = 16;
  while (i <= 18) do
  begin
    code = 'I' || i;
    pd = 139;
    p1 = case i when 16 then null when 17 then 973 else 5 end;
    select count(*), sum(id) from t where d = :pd and (:p1 is null or f1 = :p1) into :n, :s;
    select count(*), sum(id) from t where d + 0 = :pd and (:p1 is null or f1 + 0 = :p1) into :n0, :s0;
    suspend;
    i = i + 1;
  end
end^
set term ;^
