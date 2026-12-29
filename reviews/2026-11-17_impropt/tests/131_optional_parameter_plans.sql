-- Test 131: plan variants by the NULL state of the parameters (PLAN-optional-parameter-conditions.md, variant B).
-- Setting OptionalParameterPlans = 8 (alias "tst131op"): a DML statement of DSQL with guards
-- "? IS NULL" below an OR is compiled again for every set of NULL states of the guard parameters; the guards
-- are replaced by their values, so the optimizer sees only the conditions that work for this set.
-- isql sends no parameters, so every statement runs through EXECUTE STATEMENT with parameters (it is a DSQL
-- statement of the same connection). The Python script var131.py covers the client side (batch, cursor, DDL).
-- T has 100 000 rows: F1 = mod(ID * 7, 1000), F2 = mod(ID * 13, 100), F3 = mod(ID * 31, 10000), D = mod(ID, 365),
-- each with an index. M has 1 000 rows.
-- Every case prints N and S (count and sum of ID) of the statement and N0 and S0 of the control: a static PSQL
-- statement with the same conditions over expressions (F + 0), it uses no index and has no variants.
-- Expected: N = N0 and S = S0 in every row, with any value of the setting.
-- The column ACCESS shows what the running statement reads (from MON$STATEMENTS, while its cursor is open):
-- the index names of T it uses, NATURAL for a full scan of T, COND when the plan has a conditional index,
-- ORDER for a navigation by an index.
-- S1 (P01 - P08): three optional conditions, all the eight sets.
--   Expected with the setting: only the indexes of the parameters that are not NULL (the best one or two),
--   no COND; all NULL: NATURAL. Without the setting: every row "F1 F2 F3 NATURAL COND" (variant A).
-- S2 (J01 - J08): a join of M and T, conditions on both tables.
-- S3 (O01 - O04): FIRST 10 ... ORDER BY ID. Expected with the setting, all NULL: ORDER, no NATURAL.
-- S4 (L01 - L16): four optional conditions, 16 sets, the limit is 8: the sets above the limit use the
--   general plan (COND), the results are right.
-- S5 (U01 - U08): UPDATE and DELETE; N is the row count of the statement.
-- S6 (V01 - V16): other forms of the guard: IS NOT NULL, NOT, CAST, a sub-query, ON of a left join, a derived
--   table, a top-level guard (not folded), two guarded parts that are both false, a value test (no guard).
-- Results (2026-12-29, Windows x64 Release, embedded; base = v5.0-impr-opt d941c6030d, new = branch
-- feature/conditional-indexes e3717e0212; the same on Linux): N = N0 and S = S0 in every row of S1 - S4, N = N0
-- in S5, N1 - N4 = C1 - C4 in S6, on both builds. ACCESS (base: no conditional nodes and no variants, so every
-- row of S1 is "F1 NATURAL"):
--   case   new                                         meaning
--   P01    NATURAL                                     all NULL: full scan, no index
--   P02    F3                                          only F3 is set
--   P03    F2
--   P04    F3                                          F2 and F3 are set: the optimizer takes the better index
--   P05    F1
--   P06    F3
--   P07    F1
--   P08    F3
--   J01    F1                                          join by T.F1 (M is the first table)
--   J02    D
--   J03    F3
--   J05    F1                                          M.ID is set: M first, T by the index of F1
--   J06    F1 D
--   J07    F1 F3
--   O01    ORDER                                       all NULL: navigation by the primary key, no sort
--   O02    F2 ORDER
--   O03    F3
--   L01 - L08   as S1, only the indexes of the set parameters (the first eight sets get a variant)
--   L09 - L16   F1 F2 F3 D NATURAL COND                above the limit: the general plan with conditional indexes
set bail off;
set names utf8;
create database 'tst131op' user SYSDBA page_size 8192;
create table m (id int not null primary key, name varchar(30));
create table t (id int not null primary key, f1 int, f2 int, f3 int, d int, pad varchar(60));
commit;
set term ^;
execute block as declare i int = 0; begin
  while (i < 1000) do begin
    insert into m values (:i, 'name ' || :i);
    i = i + 1;
  end
  i = 0;
  while (i < 100000) do begin
    insert into t values (:i, mod(:i * 7, 1000), mod(:i * 13, 100), mod(:i * 31, 10000), mod(:i, 365), rpad('x', 60, 'y'));
    i = i + 1;
  end
end^
set term ;^
commit;
create index t_f1 on t (f1);
create index t_f2 on t (f2);
create index t_f3 on t (f3);
create index t_d on t (d);
commit;
set term ^;
-- What the running statement with this text reads
create procedure access_of (txt varchar(200)) returns (access varchar(60)) as
  declare p blob sub_type text;
begin
  in autonomous transaction do
    select first 1 s.mon$explained_plan from mon$statements s
      where s.mon$attachment_id = current_connection and s.mon$sql_text starting with :txt
        and s.mon$state <> 0
      into :p;
  access = trim(iif(p containing '"T_F1"', 'F1 ', '') || iif(p containing '"T_F2"', 'F2 ', '') ||
    iif(p containing '"T_F3"', 'F3 ', '') || iif(p containing '"T_D"', 'D ', '') ||
    iif(p containing 'Table "T" Full Scan', 'NATURAL ', '') || iif(p containing 'Conditional', 'COND ', '') ||
    iif(p containing 'Table "T" Access By ID' and p containing 'Index "RDB$PRIMARY2" Full Scan', 'ORDER ', ''));
  suspend;
end^
set term ;^
commit;

-- S1: three optional conditions
set term ^;
execute block returns (code varchar(4), n bigint, s bigint, n0 bigint, s0 bigint, access varchar(60)) as
  declare i int = 0; declare p1 int; declare p2 int; declare p3 int;
  declare q varchar(200) = 'select /* S1 */ count(*), sum(id) from t where (? is null or f1 = ?) and (? is null or f2 = ?) and (? is null or f3 = ?)';
begin
  while (i < 8) do begin
    p1 = iif(bin_and(i, 4) = 0, null, 285); p2 = iif(bin_and(i, 2) = 0, null, 5); p3 = iif(bin_and(i, 1) = 0, null, 1685);
    code = 'P' || lpad(i + 1, 2, '0');
    for execute statement (q) (p1, p1, p2, p2, p3, p3) into :n, :s do
      select access from access_of(:q) into :access;
    select count(*), sum(id) from t where (:p1 is null or f1 + 0 = :p1) and (:p2 is null or f2 + 0 = :p2) and (:p3 is null or f3 + 0 = :p3)
      into :n0, :s0;
    suspend;
    i = i + 1;
  end
end^

-- S2: a join, conditions on both tables
execute block returns (code varchar(4), n bigint, s bigint, n0 bigint, s0 bigint, access varchar(60)) as
  declare i int = 0; declare p1 int; declare p2 int; declare p3 int;
  declare q varchar(250) = 'select /* S2 */ count(*), sum(t.id) from m join t on t.f1 = m.id where (? is null or m.id = ?) and (? is null or t.f3 = ?) and (? is null or t.d = ?)';
begin
  while (i < 8) do begin
    p1 = iif(bin_and(i, 4) = 0, null, 285); p2 = iif(bin_and(i, 2) = 0, null, 1685); p3 = iif(bin_and(i, 1) = 0, null, 7);
    code = 'J' || lpad(i + 1, 2, '0');
    for execute statement (q) (p1, p1, p2, p2, p3, p3) into :n, :s do
      select access from access_of(:q) into :access;
    select count(*), sum(t.id) from m join t on t.f1 + 0 = m.id
      where (:p1 is null or m.id + 0 = :p1) and (:p2 is null or t.f3 + 0 = :p2) and (:p3 is null or t.d + 0 = :p3)
      into :n0, :s0;
    suspend;
    i = i + 1;
  end
end^

-- S3: FIRST 10 ... ORDER BY ID
execute block returns (code varchar(4), n bigint, s bigint, n0 bigint, s0 bigint, access varchar(60)) as
  declare i int = 0; declare p1 int; declare p2 int; declare id int;
  declare q varchar(200) = 'select /* S3 */ first 10 id from t where (? is null or f3 = ?) and (? is null or f2 = ?) order by id';
begin
  while (i < 4) do begin
    p1 = iif(bin_and(i, 2) = 0, null, 155); p2 = iif(bin_and(i, 1) = 0, null, 5);
    code = 'O' || lpad(i + 1, 2, '0'); n = 0; s = 0; access = null;
    for execute statement (q) (p1, p1, p2, p2) into :id do begin
      if (access is null) then select access from access_of(:q) into :access;
      n = n + 1; s = s + id;
    end
    select count(*), coalesce(sum(id), 0) from (select first 10 id from t where (:p1 is null or f3 + 0 = :p1) and (:p2 is null or f2 + 0 = :p2) order by id + 0)
      into :n0, :s0;
    suspend;
    i = i + 1;
  end
end^

-- S4: four optional conditions, 16 sets, the limit is 8
execute block returns (code varchar(4), n bigint, s bigint, n0 bigint, s0 bigint, access varchar(60)) as
  declare i int = 0; declare p1 int; declare p2 int; declare p3 int; declare p4 int;
  declare q varchar(250) = 'select /* S4 */ count(*), sum(id) from t where (? is null or f1 = ?) and (? is null or f2 = ?) and (? is null or f3 = ?) and (? is null or d = ?)';
begin
  while (i < 16) do begin
    p1 = iif(bin_and(i, 8) = 0, null, 285); p2 = iif(bin_and(i, 4) = 0, null, 5); p3 = iif(bin_and(i, 2) = 0, null, 1685);
    p4 = iif(bin_and(i, 1) = 0, null, 7);
    code = 'L' || lpad(i + 1, 2, '0');
    for execute statement (q) (p1, p1, p2, p2, p3, p3, p4, p4) into :n, :s do
      select access from access_of(:q) into :access;
    select count(*), sum(id) from t
      where (:p1 is null or f1 + 0 = :p1) and (:p2 is null or f2 + 0 = :p2) and (:p3 is null or f3 + 0 = :p3) and (:p4 is null or d + 0 = :p4)
      into :n0, :s0;
    suspend;
    i = i + 1;
  end
end^

-- S5: UPDATE and DELETE; N is the number of rows the statement changed, the changes are undone
execute block returns (code varchar(4), n bigint, n0 bigint) as
  declare i int = 0; declare p1 int; declare p2 int; declare before bigint;
begin
  while (i < 4) do begin
    p1 = iif(bin_and(i, 2) = 0, null, 1685); p2 = iif(bin_and(i, 1) = 0, null, 285);
    code = 'U' || lpad(i + 1, 2, '0');
    select count(*) from t where (:p1 is null or f3 + 0 = :p1) and (:p2 is null or f1 + 0 = :p2) into :n0;
    execute statement ('update /* S5 */ t set pad = ''changed'' where (? is null or f3 = ?) and (? is null or f1 = ?)') (p1, p1, p2, p2);
    select count(*) from t where pad = 'changed' into :n;
    update t set pad = rpad('x', 60, 'y') where pad = 'changed';
    suspend;
    code = 'U' || lpad(i + 5, 2, '0');
    select count(*) from t where (:p1 is null or f3 + 0 = :p1) and (:p2 is null or f1 + 0 = :p2) and id + 0 < 20000 into :n0;
    select count(*) from t into :before;
    execute statement ('delete /* S5 */ from t where (? is null or f3 = ?) and (? is null or f1 = ?) and id < 20000') (p1, p1, p2, p2);
    select :before - count(*) from t into :n;
    insert into t select g.id, mod(g.id * 7, 1000), mod(g.id * 13, 100), mod(g.id * 31, 10000), mod(g.id, 365), rpad('x', 60, 'y')
      from (select m1.id * 1000 + m2.id id from m m1 cross join m m2 where m1.id < 20) g
      where not exists (select 1 from t x where x.id = g.id);
    suspend;
    i = i + 1;
  end
end^
commit^

-- S6: other forms of the guard. Every form runs with P = NULL, 285, NULL, 1685
execute block returns (code varchar(4), form varchar(40), n1 bigint, n2 bigint, n3 bigint, n4 bigint, c1 bigint, c2 bigint, c3 bigint, c4 bigint) as
  declare i int = 0; declare k int; declare p int; declare n bigint;
  declare q varchar(300); declare qc varchar(300);
begin
  while (i < 16) do begin
    q = null;
    -- q: the form; qc: the control, the same condition with no guard for the parameter (no "?" below IS NULL)
    if (i = 0) then begin form = 'IS NOT NULL AND ... OR IS NULL';
      q = 'from t where ((? is not null and f3 = ?) or (? is null))'; end
    if (i = 1) then begin form = 'guard below NOT';
      q = 'from t where (not (? is not null) or f3 = ?)'; end
    if (i = 2) then begin form = 'NOT of the whole condition';
      q = 'from t where not (? is not null and f3 <> ?)'; end
    if (i = 3) then begin form = 'guard with CAST';
      q = 'from t where (cast(? as int) is null or f3 = ?)'; end
    if (i = 4) then begin form = 'sub-query';
      q = 'from t where d = 7 and exists (select 1 from m where m.id = t.f1 and (? is null or m.id = ?))'; end
    if (i = 5) then begin form = 'ON of a left join';
      q = 'from m left join t on t.f1 = m.id and (? is null or t.f3 = ?) where m.id < 20'; end
    if (i = 6) then begin form = 'derived table';
      q = 'from (select id, f3 from t where (? is null or f1 = ?)) x where x.f3 < 5000'; end
    if (i = 7) then begin form = 'top level IS NOT NULL AND';
      q = 'from t where ? is not null and f3 = ?'; end
    if (i = 8) then begin form = 'two guarded parts';
      q = 'from t where (? is not null and f3 = ?) or (? is not null and f2 = ?)'; end
    if (i = 9) then begin form = 'guard and a column test';
      q = 'from t where (? is null or f3 = ?) and (f2 is null or f2 = 5)'; end
    if (i = 10) then begin form = 'three operands';
      q = 'from t where (? is null or f3 = ? or f1 = 285)'; end
    if (i = 11) then begin form = 'HAVING';
      q = 'from (select f2, count(*) c from t group by f2 having (? is null or f2 = ?)) x'; end
    if (i = 12) then begin form = 'union';
      q = 'from (select id from t where (? is null or f3 = ?) union all select id from m where (? is null or id = ?)) x'; end
    if (i = 13) then begin form = 'guard AND guard below OR';
      q = 'from t where ((? is null and ? is null) or f3 = ?)'; end
    if (i = 14) then begin form = 'IS NOT NULL OR';
      q = 'from t where (? is not null or f3 = 1685)'; end
    if (i = 15) then begin form = 'guard in both operands';
      q = 'from t where (? is null or f3 = ?) and (? is not null or f2 = 5)'; end
    code = 'V' || lpad(i + 1, 2, '0');
    -- the control: the guards "? is null" and "? is not null" get a COALESCE form, which is no guard
    qc = replace(replace(replace(q, 'cast(? as int) is null', '? is null'),
      '? is not null', 'coalesce(?, -1) <> -1'), '? is null', 'coalesce(?, -1) = -1');
    k = 1;
    while (k <= 4) do begin
      p = decode(k, 1, null, 2, 285, 3, null, 4, 1685);
      -- the number of "?" in the form
      if (i in (0, 13, 15)) then begin
        execute statement ('select /* S6 */ count(*) ' || q) (p, p, p) into :n;
        if (k = 1) then n1 = n; if (k = 2) then n2 = n; if (k = 3) then n3 = n; if (k = 4) then n4 = n;
        execute statement ('select /* S6 control */ count(*) ' || qc) (p, p, p) into :n;
      end
      else if (i in (8, 12)) then begin
        execute statement ('select /* S6 */ count(*) ' || q) (p, p, p, p) into :n;
        if (k = 1) then n1 = n; if (k = 2) then n2 = n; if (k = 3) then n3 = n; if (k = 4) then n4 = n;
        execute statement ('select /* S6 control */ count(*) ' || qc) (p, p, p, p) into :n;
      end
      else if (i = 14) then begin
        execute statement ('select /* S6 */ count(*) ' || q) (p) into :n;
        if (k = 1) then n1 = n; if (k = 2) then n2 = n; if (k = 3) then n3 = n; if (k = 4) then n4 = n;
        execute statement ('select /* S6 control */ count(*) ' || qc) (p) into :n;
      end
      else begin
        execute statement ('select /* S6 */ count(*) ' || q) (p, p) into :n;
        if (k = 1) then n1 = n; if (k = 2) then n2 = n; if (k = 3) then n3 = n; if (k = 4) then n4 = n;
        execute statement ('select /* S6 control */ count(*) ' || qc) (p, p) into :n;
      end
      if (k = 1) then c1 = n; if (k = 2) then c2 = n; if (k = 3) then c3 = n; if (k = 4) then c4 = n;
      k = k + 1;
    end
    suspend;
    i = i + 1;
  end
end^
set term ;^
rollback;
