-- Test 112: GROUP BY p.id, u.name over p JOIN u ON u.id = p.owner (the note 4.111). The table u is joined by
-- its whole primary key to a table whose primary key is in the GROUP BY list: one row of u per group, the
-- columns of u leave the key of the hash aggregation and the estimate of the number of groups.
-- Found on the SQLStorm queries 11978 and 10412 (GROUP BY p.id, ..., u.displayname).
--
-- The same tables are made in two databases:
--   "tstrv13"  - the default settings;
--   "tstrv13x" - ExtendedStatistics = true, the statistics are collected.
-- Every case checks itself: the query is compared with the same query whose dependent column is an expression
-- (name || ''), which always stays in the key. A difference raises the exception E_DIFF and the test fails.
-- The explained plan of every case is printed for the reader: "keys: 1" where the rule works.
--
-- The rule works (keys: 1):
--   T1  - LEFT JOIN u ON u.id = p.owner, a second LEFT JOIN multiplies the rows; owners without a user;
--   T2  - an inner join with the equality in ON;
--   T3  - the equality in WHERE;
--   T4  - a chain p -> u -> g: g is joined by its primary key to u, u to p;
--   T8  - a primary key of two columns, both bound;
--   T13 - the shape of the SQLStorm query 10412: several multiplying joins, ORDER BY and FETCH FIRST.
-- The rule must not work (the column stays in the key):
--   T5  - the ON of u reads a table that is not determined (c.flag): u is matched for a part of the rows of
--         a post, the group of a post splits in two;
--   T6  - the join by a column that is not the primary key;
--   T7  - the join stands inside a null-supplying side;
--   T9  - one of the two columns of the primary key is bound;
--   T10 - a text primary key (the comparison can run under another collation);
--   T11 - a non-deterministic ON;
--   T12 - a sub-query in ON;
--   T14 - a BIGINT primary key compared with a DOUBLE PRECISION value: the comparison runs in doubles and
--         two keys are equal to one value.
set bail on;

create database 'tstrv13' user SYSDBA default character set utf8;
create exception e_diff 'the result differs';
create table u (id int not null, name varchar(40), rep int, grp int);
create table g (id int not null, title varchar(40));
create table p (id int not null, owner int, score int, code varchar(10));
create table c (id int not null, pid int, flag int);
create table k (a int not null, b int not null, v varchar(40));
create table t (code varchar(10) not null, title varchar(40));
create table w (id bigint not null, title varchar(40));
commit;
set term ^;
execute block as declare i int = 1; begin
  while (i <= 2000) do begin
    insert into u values (:i, 'user ' || mod(:i, 700), mod(:i * 7, 17), mod(:i, 60) + 1);
    i = i + 1;
  end
  i = 1;
  while (i <= 50) do begin
    insert into g values (:i, 'group ' || mod(:i, 20));
    insert into t values ('c' || :i, 'title ' || mod(:i, 9));
    insert into t values ('C' || :i, 'TITLE ' || mod(:i, 9));
    i = i + 1;
  end
  i = 0;
  while (i < 20) do begin
    -- the keys from 2^53: two neighbours give one DOUBLE PRECISION value
    insert into w values (9007199254740992 + :i, 'big ' || :i);
    i = i + 1;
  end
  i = 1;
  while (i <= 6000) do begin
    -- every 11th post has no owner, the owners above 2000 have no user
    insert into p values (:i, iif(mod(:i, 11) = 0, null, mod(:i * 13, 2300) + 1), mod(:i, 17), 'c' || (mod(:i, 70) + 1));
    insert into c values (:i * 2, mod(:i * 5, 4000) + 1, mod(:i, 2));
    insert into c values (:i * 2 + 1, mod(:i * 7, 4000) + 1, mod(:i, 3));
    i = i + 1;
  end
  i = 1;
  while (i <= 2000) do begin
    insert into k values (:i, mod(:i, 17), 'k ' || mod(:i, 300));
    insert into k values (:i, 17 + mod(:i, 5), 'x ' || mod(:i, 300));
    i = i + 1;
  end
end^
set term ;^
commit;
alter table u add constraint u_pk primary key (id);
alter table g add constraint g_pk primary key (id);
alter table p add constraint p_pk primary key (id);
alter table c add constraint c_pk primary key (id);
alter table k add constraint k_pk primary key (a, b);
alter table t add constraint t_pk primary key (code);
alter table w add constraint w_pk primary key (id);
create index p_owner on p (owner);
create index c_pid on c (pid);
create index u_rep on u (rep);
commit;

set heading off;
-- T1
set explain on;
set planonly on;
select p.id, p.score, u.name d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join u on u.id = p.owner left join c on c.pid = p.id
    group by p.id, p.score, u.name;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 bigint; declare a1 bigint; declare a2 bigint; declare a3 bigint; declare a4 bigint; declare a5 bigint;
  declare b0 bigint; declare b1 bigint; declare b2 bigint; declare b3 bigint; declare b4 bigint; declare b5 bigint;
begin
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join u on u.id = p.owner left join c on c.pid = p.id
    group by p.id, p.score, u.name) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name || '' d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join u on u.id = p.owner left join c on c.pid = p.id
    group by p.id, p.score, u.name || '') x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (a0 is distinct from b0 or a1 is distinct from b1 or a2 is distinct from b2 or a3 is distinct from b3 or a4 is distinct from b4 or a5 is distinct from b5) then
    exception e_diff 'T1: ' || a0 || '/' || b0 || ' groups, ' || a1 || '/' || b1 || ' rows, ' || a5 || '/' || b5;
end^
set term ;^
select 'T1', count(*), sum(x.n), sum(x.nc), sum(x.s) from (select p.id, p.score, u.name d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join u on u.id = p.owner left join c on c.pid = p.id
    group by p.id, p.score, u.name) x;
-- T2
set explain on;
set planonly on;
select p.id, p.score, u.name d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p join u on u.id = p.owner left join c on c.pid = p.id
    group by p.id, p.score, u.name;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 bigint; declare a1 bigint; declare a2 bigint; declare a3 bigint; declare a4 bigint; declare a5 bigint;
  declare b0 bigint; declare b1 bigint; declare b2 bigint; declare b3 bigint; declare b4 bigint; declare b5 bigint;
begin
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p join u on u.id = p.owner left join c on c.pid = p.id
    group by p.id, p.score, u.name) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name || '' d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p join u on u.id = p.owner left join c on c.pid = p.id
    group by p.id, p.score, u.name || '') x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (a0 is distinct from b0 or a1 is distinct from b1 or a2 is distinct from b2 or a3 is distinct from b3 or a4 is distinct from b4 or a5 is distinct from b5) then
    exception e_diff 'T2: ' || a0 || '/' || b0 || ' groups, ' || a1 || '/' || b1 || ' rows, ' || a5 || '/' || b5;
end^
set term ;^
select 'T2', count(*), sum(x.n), sum(x.nc), sum(x.s) from (select p.id, p.score, u.name d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p join u on u.id = p.owner left join c on c.pid = p.id
    group by p.id, p.score, u.name) x;
-- T3
set explain on;
set planonly on;
select p.id, p.score, u.name d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p, u, c where u.id = p.owner and c.pid = p.id
    group by p.id, p.score, u.name;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 bigint; declare a1 bigint; declare a2 bigint; declare a3 bigint; declare a4 bigint; declare a5 bigint;
  declare b0 bigint; declare b1 bigint; declare b2 bigint; declare b3 bigint; declare b4 bigint; declare b5 bigint;
begin
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p, u, c where u.id = p.owner and c.pid = p.id
    group by p.id, p.score, u.name) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name || '' d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p, u, c where u.id = p.owner and c.pid = p.id
    group by p.id, p.score, u.name || '') x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (a0 is distinct from b0 or a1 is distinct from b1 or a2 is distinct from b2 or a3 is distinct from b3 or a4 is distinct from b4 or a5 is distinct from b5) then
    exception e_diff 'T3: ' || a0 || '/' || b0 || ' groups, ' || a1 || '/' || b1 || ' rows, ' || a5 || '/' || b5;
end^
set term ;^
select 'T3', count(*), sum(x.n), sum(x.nc), sum(x.s) from (select p.id, p.score, u.name d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p, u, c where u.id = p.owner and c.pid = p.id
    group by p.id, p.score, u.name) x;
-- T4
set explain on;
set planonly on;
select p.id, p.score, u.name d0, g.title d1, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join u on u.id = p.owner left join g on g.id = u.grp left join c on c.pid = p.id
    group by p.id, p.score, u.name, g.title;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 bigint; declare a1 bigint; declare a2 bigint; declare a3 bigint; declare a4 bigint; declare a5 bigint;
  declare b0 bigint; declare b1 bigint; declare b2 bigint; declare b3 bigint; declare b4 bigint; declare b5 bigint;
begin
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~') || '|' || coalesce(x.d1, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name d0, g.title d1, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join u on u.id = p.owner left join g on g.id = u.grp left join c on c.pid = p.id
    group by p.id, p.score, u.name, g.title) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~') || '|' || coalesce(x.d1, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name || '' d0, g.title || '' d1, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join u on u.id = p.owner left join g on g.id = u.grp left join c on c.pid = p.id
    group by p.id, p.score, u.name || '', g.title || '') x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (a0 is distinct from b0 or a1 is distinct from b1 or a2 is distinct from b2 or a3 is distinct from b3 or a4 is distinct from b4 or a5 is distinct from b5) then
    exception e_diff 'T4: ' || a0 || '/' || b0 || ' groups, ' || a1 || '/' || b1 || ' rows, ' || a5 || '/' || b5;
end^
set term ;^
select 'T4', count(*), sum(x.n), sum(x.nc), sum(x.s) from (select p.id, p.score, u.name d0, g.title d1, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join u on u.id = p.owner left join g on g.id = u.grp left join c on c.pid = p.id
    group by p.id, p.score, u.name, g.title) x;
-- T5
set explain on;
set planonly on;
select p.id, p.score, u.name d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join c on c.pid = p.id left join u on u.id = p.owner and c.flag = 1
    group by p.id, p.score, u.name;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 bigint; declare a1 bigint; declare a2 bigint; declare a3 bigint; declare a4 bigint; declare a5 bigint;
  declare b0 bigint; declare b1 bigint; declare b2 bigint; declare b3 bigint; declare b4 bigint; declare b5 bigint;
begin
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join c on c.pid = p.id left join u on u.id = p.owner and c.flag = 1
    group by p.id, p.score, u.name) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name || '' d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join c on c.pid = p.id left join u on u.id = p.owner and c.flag = 1
    group by p.id, p.score, u.name || '') x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (a0 is distinct from b0 or a1 is distinct from b1 or a2 is distinct from b2 or a3 is distinct from b3 or a4 is distinct from b4 or a5 is distinct from b5) then
    exception e_diff 'T5: ' || a0 || '/' || b0 || ' groups, ' || a1 || '/' || b1 || ' rows, ' || a5 || '/' || b5;
end^
set term ;^
select 'T5', count(*), sum(x.n), sum(x.nc), sum(x.s) from (select p.id, p.score, u.name d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join c on c.pid = p.id left join u on u.id = p.owner and c.flag = 1
    group by p.id, p.score, u.name) x;
-- T6
set explain on;
set planonly on;
select p.id, p.score, u.name d0, count(*) n, count(p.owner) nc, sum(p.score) s, max(p.owner) m
    from p left join u on u.rep = p.score and u.id < 40
    group by p.id, p.score, u.name;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 bigint; declare a1 bigint; declare a2 bigint; declare a3 bigint; declare a4 bigint; declare a5 bigint;
  declare b0 bigint; declare b1 bigint; declare b2 bigint; declare b3 bigint; declare b4 bigint; declare b5 bigint;
begin
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name d0, count(*) n, count(p.owner) nc, sum(p.score) s, max(p.owner) m
    from p left join u on u.rep = p.score and u.id < 40
    group by p.id, p.score, u.name) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name || '' d0, count(*) n, count(p.owner) nc, sum(p.score) s, max(p.owner) m
    from p left join u on u.rep = p.score and u.id < 40
    group by p.id, p.score, u.name || '') x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (a0 is distinct from b0 or a1 is distinct from b1 or a2 is distinct from b2 or a3 is distinct from b3 or a4 is distinct from b4 or a5 is distinct from b5) then
    exception e_diff 'T6: ' || a0 || '/' || b0 || ' groups, ' || a1 || '/' || b1 || ' rows, ' || a5 || '/' || b5;
end^
set term ;^
select 'T6', count(*), sum(x.n), sum(x.nc), sum(x.s) from (select p.id, p.score, u.name d0, count(*) n, count(p.owner) nc, sum(p.score) s, max(p.owner) m
    from p left join u on u.rep = p.score and u.id < 40
    group by p.id, p.score, u.name) x;
-- T7
set explain on;
set planonly on;
select p.id, p.score, u.name d0, count(*) n, count(p.owner) nc, sum(p.score) s, max(p.owner) m
    from p left join (c left join u on u.id = 5) on c.pid = p.id
    group by p.id, p.score, u.name;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 bigint; declare a1 bigint; declare a2 bigint; declare a3 bigint; declare a4 bigint; declare a5 bigint;
  declare b0 bigint; declare b1 bigint; declare b2 bigint; declare b3 bigint; declare b4 bigint; declare b5 bigint;
begin
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name d0, count(*) n, count(p.owner) nc, sum(p.score) s, max(p.owner) m
    from p left join (c left join u on u.id = 5) on c.pid = p.id
    group by p.id, p.score, u.name) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name || '' d0, count(*) n, count(p.owner) nc, sum(p.score) s, max(p.owner) m
    from p left join (c left join u on u.id = 5) on c.pid = p.id
    group by p.id, p.score, u.name || '') x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (a0 is distinct from b0 or a1 is distinct from b1 or a2 is distinct from b2 or a3 is distinct from b3 or a4 is distinct from b4 or a5 is distinct from b5) then
    exception e_diff 'T7: ' || a0 || '/' || b0 || ' groups, ' || a1 || '/' || b1 || ' rows, ' || a5 || '/' || b5;
end^
set term ;^
select 'T7', count(*), sum(x.n), sum(x.nc), sum(x.s) from (select p.id, p.score, u.name d0, count(*) n, count(p.owner) nc, sum(p.score) s, max(p.owner) m
    from p left join (c left join u on u.id = 5) on c.pid = p.id
    group by p.id, p.score, u.name) x;
-- T8
set explain on;
set planonly on;
select p.id, p.score, k.v d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p join k on k.a = p.owner and k.b = p.score left join c on c.pid = p.id
    group by p.id, p.score, k.v;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 bigint; declare a1 bigint; declare a2 bigint; declare a3 bigint; declare a4 bigint; declare a5 bigint;
  declare b0 bigint; declare b1 bigint; declare b2 bigint; declare b3 bigint; declare b4 bigint; declare b5 bigint;
begin
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, k.v d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p join k on k.a = p.owner and k.b = p.score left join c on c.pid = p.id
    group by p.id, p.score, k.v) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, k.v || '' d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p join k on k.a = p.owner and k.b = p.score left join c on c.pid = p.id
    group by p.id, p.score, k.v || '') x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (a0 is distinct from b0 or a1 is distinct from b1 or a2 is distinct from b2 or a3 is distinct from b3 or a4 is distinct from b4 or a5 is distinct from b5) then
    exception e_diff 'T8: ' || a0 || '/' || b0 || ' groups, ' || a1 || '/' || b1 || ' rows, ' || a5 || '/' || b5;
end^
set term ;^
select 'T8', count(*), sum(x.n), sum(x.nc), sum(x.s) from (select p.id, p.score, k.v d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p join k on k.a = p.owner and k.b = p.score left join c on c.pid = p.id
    group by p.id, p.score, k.v) x;
-- T9
set explain on;
set planonly on;
select p.id, p.score, k.v d0, count(*) n, count(p.owner) nc, sum(p.score) s, max(p.owner) m
    from p join k on k.a = p.owner
    group by p.id, p.score, k.v;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 bigint; declare a1 bigint; declare a2 bigint; declare a3 bigint; declare a4 bigint; declare a5 bigint;
  declare b0 bigint; declare b1 bigint; declare b2 bigint; declare b3 bigint; declare b4 bigint; declare b5 bigint;
begin
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, k.v d0, count(*) n, count(p.owner) nc, sum(p.score) s, max(p.owner) m
    from p join k on k.a = p.owner
    group by p.id, p.score, k.v) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, k.v || '' d0, count(*) n, count(p.owner) nc, sum(p.score) s, max(p.owner) m
    from p join k on k.a = p.owner
    group by p.id, p.score, k.v || '') x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (a0 is distinct from b0 or a1 is distinct from b1 or a2 is distinct from b2 or a3 is distinct from b3 or a4 is distinct from b4 or a5 is distinct from b5) then
    exception e_diff 'T9: ' || a0 || '/' || b0 || ' groups, ' || a1 || '/' || b1 || ' rows, ' || a5 || '/' || b5;
end^
set term ;^
select 'T9', count(*), sum(x.n), sum(x.nc), sum(x.s) from (select p.id, p.score, k.v d0, count(*) n, count(p.owner) nc, sum(p.score) s, max(p.owner) m
    from p join k on k.a = p.owner
    group by p.id, p.score, k.v) x;
-- T10
set explain on;
set planonly on;
select p.id, p.score, t.title d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join t on t.code = p.code collate unicode_ci left join c on c.pid = p.id
    group by p.id, p.score, t.title;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 bigint; declare a1 bigint; declare a2 bigint; declare a3 bigint; declare a4 bigint; declare a5 bigint;
  declare b0 bigint; declare b1 bigint; declare b2 bigint; declare b3 bigint; declare b4 bigint; declare b5 bigint;
begin
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, t.title d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join t on t.code = p.code collate unicode_ci left join c on c.pid = p.id
    group by p.id, p.score, t.title) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, t.title || '' d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join t on t.code = p.code collate unicode_ci left join c on c.pid = p.id
    group by p.id, p.score, t.title || '') x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (a0 is distinct from b0 or a1 is distinct from b1 or a2 is distinct from b2 or a3 is distinct from b3 or a4 is distinct from b4 or a5 is distinct from b5) then
    exception e_diff 'T10: ' || a0 || '/' || b0 || ' groups, ' || a1 || '/' || b1 || ' rows, ' || a5 || '/' || b5;
end^
set term ;^
select 'T10', count(*), sum(x.n), sum(x.nc), sum(x.s) from (select p.id, p.score, t.title d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join t on t.code = p.code collate unicode_ci left join c on c.pid = p.id
    group by p.id, p.score, t.title) x;
-- T11
set explain on;
set planonly on;
select p.id, p.score, u.name d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join u on u.id = p.owner and rand() >= 0 left join c on c.pid = p.id
    group by p.id, p.score, u.name;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 bigint; declare a1 bigint; declare a2 bigint; declare a3 bigint; declare a4 bigint; declare a5 bigint;
  declare b0 bigint; declare b1 bigint; declare b2 bigint; declare b3 bigint; declare b4 bigint; declare b5 bigint;
begin
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join u on u.id = p.owner and rand() >= 0 left join c on c.pid = p.id
    group by p.id, p.score, u.name) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name || '' d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join u on u.id = p.owner and rand() >= 0 left join c on c.pid = p.id
    group by p.id, p.score, u.name || '') x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (a0 is distinct from b0 or a1 is distinct from b1 or a2 is distinct from b2 or a3 is distinct from b3 or a4 is distinct from b4 or a5 is distinct from b5) then
    exception e_diff 'T11: ' || a0 || '/' || b0 || ' groups, ' || a1 || '/' || b1 || ' rows, ' || a5 || '/' || b5;
end^
set term ;^
select 'T11', count(*), sum(x.n), sum(x.nc), sum(x.s) from (select p.id, p.score, u.name d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join u on u.id = p.owner and rand() >= 0 left join c on c.pid = p.id
    group by p.id, p.score, u.name) x;
-- T12
set explain on;
set planonly on;
select p.id, p.score, u.name d0, count(*) n, count(p.owner) nc, sum(p.score) s, max(p.owner) m
    from p left join u on u.id = p.owner and exists (select 1 from k x where x.a = p.id and x.b < 9)
    group by p.id, p.score, u.name;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 bigint; declare a1 bigint; declare a2 bigint; declare a3 bigint; declare a4 bigint; declare a5 bigint;
  declare b0 bigint; declare b1 bigint; declare b2 bigint; declare b3 bigint; declare b4 bigint; declare b5 bigint;
begin
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name d0, count(*) n, count(p.owner) nc, sum(p.score) s, max(p.owner) m
    from p left join u on u.id = p.owner and exists (select 1 from k x where x.a = p.id and x.b < 9)
    group by p.id, p.score, u.name) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name || '' d0, count(*) n, count(p.owner) nc, sum(p.score) s, max(p.owner) m
    from p left join u on u.id = p.owner and exists (select 1 from k x where x.a = p.id and x.b < 9)
    group by p.id, p.score, u.name || '') x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (a0 is distinct from b0 or a1 is distinct from b1 or a2 is distinct from b2 or a3 is distinct from b3 or a4 is distinct from b4 or a5 is distinct from b5) then
    exception e_diff 'T12: ' || a0 || '/' || b0 || ' groups, ' || a1 || '/' || b1 || ' rows, ' || a5 || '/' || b5;
end^
set term ;^
select 'T12', count(*), sum(x.n), sum(x.nc), sum(x.s) from (select p.id, p.score, u.name d0, count(*) n, count(p.owner) nc, sum(p.score) s, max(p.owner) m
    from p left join u on u.id = p.owner and exists (select 1 from k x where x.a = p.id and x.b < 9)
    group by p.id, p.score, u.name) x;
-- T14
set explain on;
set planonly on;
select p.id, p.score, w.title d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join w on w.id = p.score + 9007199254740992e0 left join c on c.pid = p.id
    group by p.id, p.score, w.title;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 bigint; declare a1 bigint; declare a2 bigint; declare a3 bigint; declare a4 bigint; declare a5 bigint;
  declare b0 bigint; declare b1 bigint; declare b2 bigint; declare b3 bigint; declare b4 bigint; declare b5 bigint;
begin
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, w.title d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join w on w.id = p.score + 9007199254740992e0 left join c on c.pid = p.id
    group by p.id, p.score, w.title) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, w.title || '' d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join w on w.id = p.score + 9007199254740992e0 left join c on c.pid = p.id
    group by p.id, p.score, w.title || '') x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (a0 is distinct from b0 or a1 is distinct from b1 or a2 is distinct from b2 or a3 is distinct from b3 or a4 is distinct from b4 or a5 is distinct from b5) then
    exception e_diff 'T14: ' || a0 || '/' || b0 || ' groups, ' || a1 || '/' || b1 || ' rows, ' || a5 || '/' || b5;
end^
set term ;^
select 'T14', count(*), sum(x.n), sum(x.nc), sum(x.s) from (select p.id, p.score, w.title d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join w on w.id = p.score + 9007199254740992e0 left join c on c.pid = p.id
    group by p.id, p.score, w.title) x;
-- T13
set explain on;
set planonly on;
select p.id, p.score, u.name d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join u on u.id = p.owner left join c on c.pid = p.id left join c c2 on c2.pid = p.id left join k on k.a = u.id
    group by p.id, p.score, u.name;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 bigint; declare a1 bigint; declare a2 bigint; declare a3 bigint; declare a4 bigint; declare a5 bigint;
  declare b0 bigint; declare b1 bigint; declare b2 bigint; declare b3 bigint; declare b4 bigint; declare b5 bigint;
begin
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join u on u.id = p.owner left join c on c.pid = p.id left join c c2 on c2.pid = p.id left join k on k.a = u.id
    group by p.id, p.score, u.name) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name || '' d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join u on u.id = p.owner left join c on c.pid = p.id left join c c2 on c2.pid = p.id left join k on k.a = u.id
    group by p.id, p.score, u.name || '') x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (a0 is distinct from b0 or a1 is distinct from b1 or a2 is distinct from b2 or a3 is distinct from b3 or a4 is distinct from b4 or a5 is distinct from b5) then
    exception e_diff 'T13: ' || a0 || '/' || b0 || ' groups, ' || a1 || '/' || b1 || ' rows, ' || a5 || '/' || b5;
end^
set term ;^
select 'T13', count(*), sum(x.n), sum(x.nc), sum(x.s) from (select p.id, p.score, u.name d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join u on u.id = p.owner left join c on c.pid = p.id left join c c2 on c2.pid = p.id left join k on k.a = u.id
    group by p.id, p.score, u.name) x;
-- T13 with ORDER BY and FETCH FIRST: the top rows of the two forms are the same
set term ^;
execute block as
  declare a0 bigint; declare a1 bigint; declare a2 bigint; declare a3 bigint; declare a4 bigint; declare a5 bigint;
  declare b0 bigint; declare b1 bigint; declare b2 bigint; declare b3 bigint; declare b4 bigint; declare b5 bigint;
begin
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join u on u.id = p.owner left join c on c.pid = p.id left join c c2 on c2.pid = p.id left join k on k.a = u.id
    group by p.id, p.score, u.name
    order by p.score desc, p.id fetch first 100 rows only) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name || '' d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join u on u.id = p.owner left join c on c.pid = p.id left join c c2 on c2.pid = p.id left join k on k.a = u.id
    group by p.id, p.score, u.name || ''
    order by p.score desc, p.id fetch first 100 rows only) x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (a0 is distinct from b0 or a1 is distinct from b1 or a2 is distinct from b2 or a3 is distinct from b3 or a4 is distinct from b4 or a5 is distinct from b5) then
    exception e_diff 'T13 top: ' || a0 || '/' || b0 || ' groups, ' || a1 || '/' || b1 || ' rows, ' || a5 || '/' || b5;
end^
set term ;^
commit;

create database 'tstrv13x' user SYSDBA default character set utf8;
create exception e_diff 'the result differs';
create table u (id int not null, name varchar(40), rep int, grp int);
create table g (id int not null, title varchar(40));
create table p (id int not null, owner int, score int, code varchar(10));
create table c (id int not null, pid int, flag int);
create table k (a int not null, b int not null, v varchar(40));
create table t (code varchar(10) not null, title varchar(40));
create table w (id bigint not null, title varchar(40));
commit;
set term ^;
execute block as declare i int = 1; begin
  while (i <= 2000) do begin
    insert into u values (:i, 'user ' || mod(:i, 700), mod(:i * 7, 17), mod(:i, 60) + 1);
    i = i + 1;
  end
  i = 1;
  while (i <= 50) do begin
    insert into g values (:i, 'group ' || mod(:i, 20));
    insert into t values ('c' || :i, 'title ' || mod(:i, 9));
    insert into t values ('C' || :i, 'TITLE ' || mod(:i, 9));
    i = i + 1;
  end
  i = 0;
  while (i < 20) do begin
    -- the keys from 2^53: two neighbours give one DOUBLE PRECISION value
    insert into w values (9007199254740992 + :i, 'big ' || :i);
    i = i + 1;
  end
  i = 1;
  while (i <= 6000) do begin
    -- every 11th post has no owner, the owners above 2000 have no user
    insert into p values (:i, iif(mod(:i, 11) = 0, null, mod(:i * 13, 2300) + 1), mod(:i, 17), 'c' || (mod(:i, 70) + 1));
    insert into c values (:i * 2, mod(:i * 5, 4000) + 1, mod(:i, 2));
    insert into c values (:i * 2 + 1, mod(:i * 7, 4000) + 1, mod(:i, 3));
    i = i + 1;
  end
  i = 1;
  while (i <= 2000) do begin
    insert into k values (:i, mod(:i, 17), 'k ' || mod(:i, 300));
    insert into k values (:i, 17 + mod(:i, 5), 'x ' || mod(:i, 300));
    i = i + 1;
  end
end^
set term ;^
commit;
alter table u add constraint u_pk primary key (id);
alter table g add constraint g_pk primary key (id);
alter table p add constraint p_pk primary key (id);
alter table c add constraint c_pk primary key (id);
alter table k add constraint k_pk primary key (a, b);
alter table t add constraint t_pk primary key (code);
alter table w add constraint w_pk primary key (id);
create index p_owner on p (owner);
create index c_pid on c (pid);
create index u_rep on u (rep);
commit;

alter database add extended statistics;
commit;
alter database refresh statistics;
commit;

set heading off;
-- T1
set explain on;
set planonly on;
select p.id, p.score, u.name d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join u on u.id = p.owner left join c on c.pid = p.id
    group by p.id, p.score, u.name;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 bigint; declare a1 bigint; declare a2 bigint; declare a3 bigint; declare a4 bigint; declare a5 bigint;
  declare b0 bigint; declare b1 bigint; declare b2 bigint; declare b3 bigint; declare b4 bigint; declare b5 bigint;
begin
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join u on u.id = p.owner left join c on c.pid = p.id
    group by p.id, p.score, u.name) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name || '' d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join u on u.id = p.owner left join c on c.pid = p.id
    group by p.id, p.score, u.name || '') x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (a0 is distinct from b0 or a1 is distinct from b1 or a2 is distinct from b2 or a3 is distinct from b3 or a4 is distinct from b4 or a5 is distinct from b5) then
    exception e_diff 'T1: ' || a0 || '/' || b0 || ' groups, ' || a1 || '/' || b1 || ' rows, ' || a5 || '/' || b5;
end^
set term ;^
select 'T1', count(*), sum(x.n), sum(x.nc), sum(x.s) from (select p.id, p.score, u.name d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join u on u.id = p.owner left join c on c.pid = p.id
    group by p.id, p.score, u.name) x;
-- T2
set explain on;
set planonly on;
select p.id, p.score, u.name d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p join u on u.id = p.owner left join c on c.pid = p.id
    group by p.id, p.score, u.name;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 bigint; declare a1 bigint; declare a2 bigint; declare a3 bigint; declare a4 bigint; declare a5 bigint;
  declare b0 bigint; declare b1 bigint; declare b2 bigint; declare b3 bigint; declare b4 bigint; declare b5 bigint;
begin
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p join u on u.id = p.owner left join c on c.pid = p.id
    group by p.id, p.score, u.name) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name || '' d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p join u on u.id = p.owner left join c on c.pid = p.id
    group by p.id, p.score, u.name || '') x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (a0 is distinct from b0 or a1 is distinct from b1 or a2 is distinct from b2 or a3 is distinct from b3 or a4 is distinct from b4 or a5 is distinct from b5) then
    exception e_diff 'T2: ' || a0 || '/' || b0 || ' groups, ' || a1 || '/' || b1 || ' rows, ' || a5 || '/' || b5;
end^
set term ;^
select 'T2', count(*), sum(x.n), sum(x.nc), sum(x.s) from (select p.id, p.score, u.name d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p join u on u.id = p.owner left join c on c.pid = p.id
    group by p.id, p.score, u.name) x;
-- T3
set explain on;
set planonly on;
select p.id, p.score, u.name d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p, u, c where u.id = p.owner and c.pid = p.id
    group by p.id, p.score, u.name;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 bigint; declare a1 bigint; declare a2 bigint; declare a3 bigint; declare a4 bigint; declare a5 bigint;
  declare b0 bigint; declare b1 bigint; declare b2 bigint; declare b3 bigint; declare b4 bigint; declare b5 bigint;
begin
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p, u, c where u.id = p.owner and c.pid = p.id
    group by p.id, p.score, u.name) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name || '' d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p, u, c where u.id = p.owner and c.pid = p.id
    group by p.id, p.score, u.name || '') x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (a0 is distinct from b0 or a1 is distinct from b1 or a2 is distinct from b2 or a3 is distinct from b3 or a4 is distinct from b4 or a5 is distinct from b5) then
    exception e_diff 'T3: ' || a0 || '/' || b0 || ' groups, ' || a1 || '/' || b1 || ' rows, ' || a5 || '/' || b5;
end^
set term ;^
select 'T3', count(*), sum(x.n), sum(x.nc), sum(x.s) from (select p.id, p.score, u.name d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p, u, c where u.id = p.owner and c.pid = p.id
    group by p.id, p.score, u.name) x;
-- T4
set explain on;
set planonly on;
select p.id, p.score, u.name d0, g.title d1, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join u on u.id = p.owner left join g on g.id = u.grp left join c on c.pid = p.id
    group by p.id, p.score, u.name, g.title;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 bigint; declare a1 bigint; declare a2 bigint; declare a3 bigint; declare a4 bigint; declare a5 bigint;
  declare b0 bigint; declare b1 bigint; declare b2 bigint; declare b3 bigint; declare b4 bigint; declare b5 bigint;
begin
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~') || '|' || coalesce(x.d1, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name d0, g.title d1, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join u on u.id = p.owner left join g on g.id = u.grp left join c on c.pid = p.id
    group by p.id, p.score, u.name, g.title) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~') || '|' || coalesce(x.d1, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name || '' d0, g.title || '' d1, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join u on u.id = p.owner left join g on g.id = u.grp left join c on c.pid = p.id
    group by p.id, p.score, u.name || '', g.title || '') x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (a0 is distinct from b0 or a1 is distinct from b1 or a2 is distinct from b2 or a3 is distinct from b3 or a4 is distinct from b4 or a5 is distinct from b5) then
    exception e_diff 'T4: ' || a0 || '/' || b0 || ' groups, ' || a1 || '/' || b1 || ' rows, ' || a5 || '/' || b5;
end^
set term ;^
select 'T4', count(*), sum(x.n), sum(x.nc), sum(x.s) from (select p.id, p.score, u.name d0, g.title d1, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join u on u.id = p.owner left join g on g.id = u.grp left join c on c.pid = p.id
    group by p.id, p.score, u.name, g.title) x;
-- T5
set explain on;
set planonly on;
select p.id, p.score, u.name d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join c on c.pid = p.id left join u on u.id = p.owner and c.flag = 1
    group by p.id, p.score, u.name;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 bigint; declare a1 bigint; declare a2 bigint; declare a3 bigint; declare a4 bigint; declare a5 bigint;
  declare b0 bigint; declare b1 bigint; declare b2 bigint; declare b3 bigint; declare b4 bigint; declare b5 bigint;
begin
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join c on c.pid = p.id left join u on u.id = p.owner and c.flag = 1
    group by p.id, p.score, u.name) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name || '' d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join c on c.pid = p.id left join u on u.id = p.owner and c.flag = 1
    group by p.id, p.score, u.name || '') x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (a0 is distinct from b0 or a1 is distinct from b1 or a2 is distinct from b2 or a3 is distinct from b3 or a4 is distinct from b4 or a5 is distinct from b5) then
    exception e_diff 'T5: ' || a0 || '/' || b0 || ' groups, ' || a1 || '/' || b1 || ' rows, ' || a5 || '/' || b5;
end^
set term ;^
select 'T5', count(*), sum(x.n), sum(x.nc), sum(x.s) from (select p.id, p.score, u.name d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join c on c.pid = p.id left join u on u.id = p.owner and c.flag = 1
    group by p.id, p.score, u.name) x;
-- T6
set explain on;
set planonly on;
select p.id, p.score, u.name d0, count(*) n, count(p.owner) nc, sum(p.score) s, max(p.owner) m
    from p left join u on u.rep = p.score and u.id < 40
    group by p.id, p.score, u.name;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 bigint; declare a1 bigint; declare a2 bigint; declare a3 bigint; declare a4 bigint; declare a5 bigint;
  declare b0 bigint; declare b1 bigint; declare b2 bigint; declare b3 bigint; declare b4 bigint; declare b5 bigint;
begin
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name d0, count(*) n, count(p.owner) nc, sum(p.score) s, max(p.owner) m
    from p left join u on u.rep = p.score and u.id < 40
    group by p.id, p.score, u.name) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name || '' d0, count(*) n, count(p.owner) nc, sum(p.score) s, max(p.owner) m
    from p left join u on u.rep = p.score and u.id < 40
    group by p.id, p.score, u.name || '') x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (a0 is distinct from b0 or a1 is distinct from b1 or a2 is distinct from b2 or a3 is distinct from b3 or a4 is distinct from b4 or a5 is distinct from b5) then
    exception e_diff 'T6: ' || a0 || '/' || b0 || ' groups, ' || a1 || '/' || b1 || ' rows, ' || a5 || '/' || b5;
end^
set term ;^
select 'T6', count(*), sum(x.n), sum(x.nc), sum(x.s) from (select p.id, p.score, u.name d0, count(*) n, count(p.owner) nc, sum(p.score) s, max(p.owner) m
    from p left join u on u.rep = p.score and u.id < 40
    group by p.id, p.score, u.name) x;
-- T7
set explain on;
set planonly on;
select p.id, p.score, u.name d0, count(*) n, count(p.owner) nc, sum(p.score) s, max(p.owner) m
    from p left join (c left join u on u.id = 5) on c.pid = p.id
    group by p.id, p.score, u.name;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 bigint; declare a1 bigint; declare a2 bigint; declare a3 bigint; declare a4 bigint; declare a5 bigint;
  declare b0 bigint; declare b1 bigint; declare b2 bigint; declare b3 bigint; declare b4 bigint; declare b5 bigint;
begin
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name d0, count(*) n, count(p.owner) nc, sum(p.score) s, max(p.owner) m
    from p left join (c left join u on u.id = 5) on c.pid = p.id
    group by p.id, p.score, u.name) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name || '' d0, count(*) n, count(p.owner) nc, sum(p.score) s, max(p.owner) m
    from p left join (c left join u on u.id = 5) on c.pid = p.id
    group by p.id, p.score, u.name || '') x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (a0 is distinct from b0 or a1 is distinct from b1 or a2 is distinct from b2 or a3 is distinct from b3 or a4 is distinct from b4 or a5 is distinct from b5) then
    exception e_diff 'T7: ' || a0 || '/' || b0 || ' groups, ' || a1 || '/' || b1 || ' rows, ' || a5 || '/' || b5;
end^
set term ;^
select 'T7', count(*), sum(x.n), sum(x.nc), sum(x.s) from (select p.id, p.score, u.name d0, count(*) n, count(p.owner) nc, sum(p.score) s, max(p.owner) m
    from p left join (c left join u on u.id = 5) on c.pid = p.id
    group by p.id, p.score, u.name) x;
-- T8
set explain on;
set planonly on;
select p.id, p.score, k.v d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p join k on k.a = p.owner and k.b = p.score left join c on c.pid = p.id
    group by p.id, p.score, k.v;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 bigint; declare a1 bigint; declare a2 bigint; declare a3 bigint; declare a4 bigint; declare a5 bigint;
  declare b0 bigint; declare b1 bigint; declare b2 bigint; declare b3 bigint; declare b4 bigint; declare b5 bigint;
begin
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, k.v d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p join k on k.a = p.owner and k.b = p.score left join c on c.pid = p.id
    group by p.id, p.score, k.v) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, k.v || '' d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p join k on k.a = p.owner and k.b = p.score left join c on c.pid = p.id
    group by p.id, p.score, k.v || '') x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (a0 is distinct from b0 or a1 is distinct from b1 or a2 is distinct from b2 or a3 is distinct from b3 or a4 is distinct from b4 or a5 is distinct from b5) then
    exception e_diff 'T8: ' || a0 || '/' || b0 || ' groups, ' || a1 || '/' || b1 || ' rows, ' || a5 || '/' || b5;
end^
set term ;^
select 'T8', count(*), sum(x.n), sum(x.nc), sum(x.s) from (select p.id, p.score, k.v d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p join k on k.a = p.owner and k.b = p.score left join c on c.pid = p.id
    group by p.id, p.score, k.v) x;
-- T9
set explain on;
set planonly on;
select p.id, p.score, k.v d0, count(*) n, count(p.owner) nc, sum(p.score) s, max(p.owner) m
    from p join k on k.a = p.owner
    group by p.id, p.score, k.v;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 bigint; declare a1 bigint; declare a2 bigint; declare a3 bigint; declare a4 bigint; declare a5 bigint;
  declare b0 bigint; declare b1 bigint; declare b2 bigint; declare b3 bigint; declare b4 bigint; declare b5 bigint;
begin
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, k.v d0, count(*) n, count(p.owner) nc, sum(p.score) s, max(p.owner) m
    from p join k on k.a = p.owner
    group by p.id, p.score, k.v) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, k.v || '' d0, count(*) n, count(p.owner) nc, sum(p.score) s, max(p.owner) m
    from p join k on k.a = p.owner
    group by p.id, p.score, k.v || '') x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (a0 is distinct from b0 or a1 is distinct from b1 or a2 is distinct from b2 or a3 is distinct from b3 or a4 is distinct from b4 or a5 is distinct from b5) then
    exception e_diff 'T9: ' || a0 || '/' || b0 || ' groups, ' || a1 || '/' || b1 || ' rows, ' || a5 || '/' || b5;
end^
set term ;^
select 'T9', count(*), sum(x.n), sum(x.nc), sum(x.s) from (select p.id, p.score, k.v d0, count(*) n, count(p.owner) nc, sum(p.score) s, max(p.owner) m
    from p join k on k.a = p.owner
    group by p.id, p.score, k.v) x;
-- T10
set explain on;
set planonly on;
select p.id, p.score, t.title d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join t on t.code = p.code collate unicode_ci left join c on c.pid = p.id
    group by p.id, p.score, t.title;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 bigint; declare a1 bigint; declare a2 bigint; declare a3 bigint; declare a4 bigint; declare a5 bigint;
  declare b0 bigint; declare b1 bigint; declare b2 bigint; declare b3 bigint; declare b4 bigint; declare b5 bigint;
begin
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, t.title d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join t on t.code = p.code collate unicode_ci left join c on c.pid = p.id
    group by p.id, p.score, t.title) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, t.title || '' d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join t on t.code = p.code collate unicode_ci left join c on c.pid = p.id
    group by p.id, p.score, t.title || '') x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (a0 is distinct from b0 or a1 is distinct from b1 or a2 is distinct from b2 or a3 is distinct from b3 or a4 is distinct from b4 or a5 is distinct from b5) then
    exception e_diff 'T10: ' || a0 || '/' || b0 || ' groups, ' || a1 || '/' || b1 || ' rows, ' || a5 || '/' || b5;
end^
set term ;^
select 'T10', count(*), sum(x.n), sum(x.nc), sum(x.s) from (select p.id, p.score, t.title d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join t on t.code = p.code collate unicode_ci left join c on c.pid = p.id
    group by p.id, p.score, t.title) x;
-- T11
set explain on;
set planonly on;
select p.id, p.score, u.name d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join u on u.id = p.owner and rand() >= 0 left join c on c.pid = p.id
    group by p.id, p.score, u.name;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 bigint; declare a1 bigint; declare a2 bigint; declare a3 bigint; declare a4 bigint; declare a5 bigint;
  declare b0 bigint; declare b1 bigint; declare b2 bigint; declare b3 bigint; declare b4 bigint; declare b5 bigint;
begin
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join u on u.id = p.owner and rand() >= 0 left join c on c.pid = p.id
    group by p.id, p.score, u.name) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name || '' d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join u on u.id = p.owner and rand() >= 0 left join c on c.pid = p.id
    group by p.id, p.score, u.name || '') x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (a0 is distinct from b0 or a1 is distinct from b1 or a2 is distinct from b2 or a3 is distinct from b3 or a4 is distinct from b4 or a5 is distinct from b5) then
    exception e_diff 'T11: ' || a0 || '/' || b0 || ' groups, ' || a1 || '/' || b1 || ' rows, ' || a5 || '/' || b5;
end^
set term ;^
select 'T11', count(*), sum(x.n), sum(x.nc), sum(x.s) from (select p.id, p.score, u.name d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join u on u.id = p.owner and rand() >= 0 left join c on c.pid = p.id
    group by p.id, p.score, u.name) x;
-- T12
set explain on;
set planonly on;
select p.id, p.score, u.name d0, count(*) n, count(p.owner) nc, sum(p.score) s, max(p.owner) m
    from p left join u on u.id = p.owner and exists (select 1 from k x where x.a = p.id and x.b < 9)
    group by p.id, p.score, u.name;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 bigint; declare a1 bigint; declare a2 bigint; declare a3 bigint; declare a4 bigint; declare a5 bigint;
  declare b0 bigint; declare b1 bigint; declare b2 bigint; declare b3 bigint; declare b4 bigint; declare b5 bigint;
begin
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name d0, count(*) n, count(p.owner) nc, sum(p.score) s, max(p.owner) m
    from p left join u on u.id = p.owner and exists (select 1 from k x where x.a = p.id and x.b < 9)
    group by p.id, p.score, u.name) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name || '' d0, count(*) n, count(p.owner) nc, sum(p.score) s, max(p.owner) m
    from p left join u on u.id = p.owner and exists (select 1 from k x where x.a = p.id and x.b < 9)
    group by p.id, p.score, u.name || '') x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (a0 is distinct from b0 or a1 is distinct from b1 or a2 is distinct from b2 or a3 is distinct from b3 or a4 is distinct from b4 or a5 is distinct from b5) then
    exception e_diff 'T12: ' || a0 || '/' || b0 || ' groups, ' || a1 || '/' || b1 || ' rows, ' || a5 || '/' || b5;
end^
set term ;^
select 'T12', count(*), sum(x.n), sum(x.nc), sum(x.s) from (select p.id, p.score, u.name d0, count(*) n, count(p.owner) nc, sum(p.score) s, max(p.owner) m
    from p left join u on u.id = p.owner and exists (select 1 from k x where x.a = p.id and x.b < 9)
    group by p.id, p.score, u.name) x;
-- T14
set explain on;
set planonly on;
select p.id, p.score, w.title d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join w on w.id = p.score + 9007199254740992e0 left join c on c.pid = p.id
    group by p.id, p.score, w.title;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 bigint; declare a1 bigint; declare a2 bigint; declare a3 bigint; declare a4 bigint; declare a5 bigint;
  declare b0 bigint; declare b1 bigint; declare b2 bigint; declare b3 bigint; declare b4 bigint; declare b5 bigint;
begin
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, w.title d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join w on w.id = p.score + 9007199254740992e0 left join c on c.pid = p.id
    group by p.id, p.score, w.title) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, w.title || '' d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join w on w.id = p.score + 9007199254740992e0 left join c on c.pid = p.id
    group by p.id, p.score, w.title || '') x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (a0 is distinct from b0 or a1 is distinct from b1 or a2 is distinct from b2 or a3 is distinct from b3 or a4 is distinct from b4 or a5 is distinct from b5) then
    exception e_diff 'T14: ' || a0 || '/' || b0 || ' groups, ' || a1 || '/' || b1 || ' rows, ' || a5 || '/' || b5;
end^
set term ;^
select 'T14', count(*), sum(x.n), sum(x.nc), sum(x.s) from (select p.id, p.score, w.title d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join w on w.id = p.score + 9007199254740992e0 left join c on c.pid = p.id
    group by p.id, p.score, w.title) x;
-- T13
set explain on;
set planonly on;
select p.id, p.score, u.name d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join u on u.id = p.owner left join c on c.pid = p.id left join c c2 on c2.pid = p.id left join k on k.a = u.id
    group by p.id, p.score, u.name;
set planonly off;
set explain off;
set term ^;
execute block as
  declare a0 bigint; declare a1 bigint; declare a2 bigint; declare a3 bigint; declare a4 bigint; declare a5 bigint;
  declare b0 bigint; declare b1 bigint; declare b2 bigint; declare b3 bigint; declare b4 bigint; declare b5 bigint;
begin
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join u on u.id = p.owner left join c on c.pid = p.id left join c c2 on c2.pid = p.id left join k on k.a = u.id
    group by p.id, p.score, u.name) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name || '' d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join u on u.id = p.owner left join c on c.pid = p.id left join c c2 on c2.pid = p.id left join k on k.a = u.id
    group by p.id, p.score, u.name || '') x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (a0 is distinct from b0 or a1 is distinct from b1 or a2 is distinct from b2 or a3 is distinct from b3 or a4 is distinct from b4 or a5 is distinct from b5) then
    exception e_diff 'T13: ' || a0 || '/' || b0 || ' groups, ' || a1 || '/' || b1 || ' rows, ' || a5 || '/' || b5;
end^
set term ;^
select 'T13', count(*), sum(x.n), sum(x.nc), sum(x.s) from (select p.id, p.score, u.name d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join u on u.id = p.owner left join c on c.pid = p.id left join c c2 on c2.pid = p.id left join k on k.a = u.id
    group by p.id, p.score, u.name) x;
-- T13 with ORDER BY and FETCH FIRST: the top rows of the two forms are the same
set term ^;
execute block as
  declare a0 bigint; declare a1 bigint; declare a2 bigint; declare a3 bigint; declare a4 bigint; declare a5 bigint;
  declare b0 bigint; declare b1 bigint; declare b2 bigint; declare b3 bigint; declare b4 bigint; declare b5 bigint;
begin
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join u on u.id = p.owner left join c on c.pid = p.id left join c c2 on c2.pid = p.id left join k on k.a = u.id
    group by p.id, p.score, u.name
    order by p.score desc, p.id fetch first 100 rows only) x
  into :a0, :a1, :a2, :a3, :a4, :a5;
  select count(*), sum(x.n), sum(x.nc), sum(x.s), sum(x.m),
    sum(cast(mod(hash(x.id || '|' || x.score || '|' || coalesce(x.d0, '~')), 1000003) as bigint) * (x.n + x.nc + 1))
  from (select p.id, p.score, u.name || '' d0, count(*) n, count(c.id) nc, sum(c.flag) s, max(c.id) m
    from p left join u on u.id = p.owner left join c on c.pid = p.id left join c c2 on c2.pid = p.id left join k on k.a = u.id
    group by p.id, p.score, u.name || ''
    order by p.score desc, p.id fetch first 100 rows only) x
  into :b0, :b1, :b2, :b3, :b4, :b5;
  if (a0 is distinct from b0 or a1 is distinct from b1 or a2 is distinct from b2 or a3 is distinct from b3 or a4 is distinct from b4 or a5 is distinct from b5) then
    exception e_diff 'T13 top: ' || a0 || '/' || b0 || ' groups, ' || a1 || '/' || b1 || ' rows, ' || a5 || '/' || b5;
end^
set term ;^
commit;
