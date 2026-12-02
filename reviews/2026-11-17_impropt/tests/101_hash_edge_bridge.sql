-- Test 101: the join order search follows an equality without an index to a bridge stream (a hash edge).
-- The optimizer note 4.80. The setting JoinOrderHashEdges (true by default).
-- The search goes from stream to stream by the index relationships only. D2 is bound to D1 by the week
-- number, and no index holds the week number, so no order joins D2 after D1. The key of INV is
-- (inv_date_sk, inv_item_sk, inv_wh_sk): its first field comes from D2, its second field from the sale. Before
-- the change every complete order started from the full scan of INV.
-- The aliases: "tsthedge" (default settings), "tsthedgeoff" (JoinOrderHashEdges = false), "tsthedgedp"
-- (JoinOrderDP = true). Every alias gets a database of its own with the same data: two aliases with
-- settings cannot point to one file.
-- Expected with the hash edges (H01-H06, P01, P02): CS is the leader, D2 is hashed (HASH (..., D2 NATURAL)),
-- INV is read by INV_PK. H07 (FIRST) and H08 (explicit PLAN) get no hash edge.
-- Expected without them (N01-N06): INV NATURAL is the leader.
-- The counts of H01-H06 must be equal to the counts of N01-N06 and of P01, P02.
-- Expected rows: H01, H03, H04, H05, H08, N01, N03, N04, N05, P01: 30 692; H02, N02, P02: 14 320;
-- H06, N06: 30 30; H07: 5.
-- Expected plans: H01, H03, H04, H05, P01: PLAN JOIN (HASH (HASH (CS NATURAL, D1 NATURAL), D2 NATURAL), INV INDEX (INV_PK));
-- N01, N03, N04, N05: PLAN HASH (HASH (HASH (INV NATURAL, D2 NATURAL), CS NATURAL), D1 NATURAL).
set bail off;
set names utf8;
create database 'tsthedge' user SYSDBA default character set utf8;
create table dd (d_date_sk int not null primary key, d_week_seq int, d_year int, d_dow int);
create table it (i_item_sk int not null primary key, i_cat varchar(10));
create table wh (w_wh_sk int not null primary key, w_name varchar(20));
create table inv (inv_date_sk int not null, inv_item_sk int not null, inv_wh_sk int not null, inv_qty int,
  constraint inv_pk primary key (inv_date_sk, inv_item_sk, inv_wh_sk));
create table cs (cs_item_sk int not null, cs_order_number int not null, cs_sold_date_sk int, cs_qty int,
  cs_cost int, constraint cs_pk primary key (cs_item_sk, cs_order_number));
commit;
set term ^;
execute block as
  declare i int;
  declare j int;
begin
  -- 7300 days, 20 years of 365 days from 1990; a week is 7 days
  i = 1;
  while (i <= 7300) do
  begin
    insert into dd values (:i, (:i - 1) / 7 + 1, 1990 + (:i - 1) / 365, mod(:i - 1, 7));
    i = i + 1;
  end
  i = 1;
  while (i <= 300) do
  begin
    insert into it values (:i, iif(mod(:i, 10) < 3, 'Books', 'Other'));
    i = i + 1;
  end
  insert into wh values (1, 'first');
  insert into wh values (2, 'second');
  -- the inventory: the first day of every week, every item, one warehouse per item
  i = 1;
  while (i <= 7300) do
  begin
    j = 1;
    while (j <= 300) do
    begin
      insert into inv values (:i, :j, mod(:j, 2) + 1, mod(:i + :j, 50));
      j = j + 1;
    end
    i = i + 7;
  end
  -- 30 000 sales
  i = 1;
  while (i <= 30000) do
  begin
    insert into cs values (mod(:i, 300) + 1, :i, 1 + mod(:i * 7, 7300), mod(:i, 40) + 10, mod(:i, 100));
    i = i + 1;
  end
end^
set term ;^
commit;
set statistics index inv_pk;
set statistics index cs_pk;
commit;
set plan on;
-- H01: the sale, its day, the days of the same week, the inventory of the item on those days
select 'H01' q, count(*) c, sum(inv_qty) s from cs
join dd d1 on cs_sold_date_sk = d1.d_date_sk
join dd d2 on d1.d_week_seq = d2.d_week_seq
join inv on inv_date_sk = d2.d_date_sk and inv_item_sk = cs_item_sk
where cs_cost between 40 and 41 and d1.d_year = 1998;
-- H02: the third field of the key of INV comes from one more table
select 'H02' q, count(*) c, sum(inv_qty) s from cs
join inv on cs_item_sk = inv_item_sk
join wh on w_wh_sk = inv_wh_sk
join it on i_item_sk = cs_item_sk
join dd d1 on cs_sold_date_sk = d1.d_date_sk
join dd d2 on inv_date_sk = d2.d_date_sk
where d1.d_week_seq = d2.d_week_seq and inv_qty < cs_qty
  and d1.d_year = 1998 and i_cat = 'Books' and cs_cost between 40 and 45;
-- H03: the key of the hash edge is IS NOT DISTINCT FROM
select 'H03' q, count(*) c, sum(inv_qty) s from cs
join dd d1 on cs_sold_date_sk = d1.d_date_sk
join dd d2 on d1.d_week_seq is not distinct from d2.d_week_seq
join inv on inv_date_sk = d2.d_date_sk and inv_item_sk = cs_item_sk
where cs_cost between 40 and 41 and d1.d_year = 1998;
-- H04: the key of the hash edge is an expression
select 'H04' q, count(*) c, sum(inv_qty) s from cs
join dd d1 on cs_sold_date_sk = d1.d_date_sk
join dd d2 on d1.d_week_seq + 1 = d2.d_week_seq + 1
join inv on inv_date_sk = d2.d_date_sk and inv_item_sk = cs_item_sk
where cs_cost between 40 and 41 and d1.d_year = 1998;
-- H05: the bridge has a filter of its own
select 'H05' q, count(*) c, sum(inv_qty) s from cs
join dd d1 on cs_sold_date_sk = d1.d_date_sk
join dd d2 on d1.d_week_seq = d2.d_week_seq
join inv on inv_date_sk = d2.d_date_sk and inv_item_sk = cs_item_sk
where cs_cost between 40 and 41 and d1.d_year = 1998 and d2.d_dow = 0;
-- H06: a left join after the inner joins
select 'H06' q, count(*) c, count(i_item_sk) m from cs
join dd d1 on cs_sold_date_sk = d1.d_date_sk
join dd d2 on d1.d_week_seq = d2.d_week_seq
join inv on inv_date_sk = d2.d_date_sk and inv_item_sk = cs_item_sk
left join it on i_item_sk = inv_item_sk and i_cat = 'Books'
where cs_cost between 40 and 41 and d1.d_year = 1998;
-- H07: FIRST - no hash edge is added
select 'H07' q, count(*) c from (
  select first 5 cs_order_number from cs
  join dd d1 on cs_sold_date_sk = d1.d_date_sk
  join dd d2 on d1.d_week_seq = d2.d_week_seq
  join inv on inv_date_sk = d2.d_date_sk and inv_item_sk = cs_item_sk
  where cs_cost between 40 and 41 and d1.d_year = 1998) t;
-- H08: an explicit PLAN keeps its order
select 'H08' q, count(*) c, sum(inv_qty) s from cs
join dd d1 on cs_sold_date_sk = d1.d_date_sk
join dd d2 on d1.d_week_seq = d2.d_week_seq
join inv on inv_date_sk = d2.d_date_sk and inv_item_sk = cs_item_sk
where cs_cost between 40 and 41 and d1.d_year = 1998
plan join (inv natural, d2 index (rdb$primary1), cs index (cs_pk), d1 index (rdb$primary1));
commit;
drop database;
create database 'tsthedgeoff' user SYSDBA default character set utf8;
create table dd (d_date_sk int not null primary key, d_week_seq int, d_year int, d_dow int);
create table it (i_item_sk int not null primary key, i_cat varchar(10));
create table wh (w_wh_sk int not null primary key, w_name varchar(20));
create table inv (inv_date_sk int not null, inv_item_sk int not null, inv_wh_sk int not null, inv_qty int,
  constraint inv_pk primary key (inv_date_sk, inv_item_sk, inv_wh_sk));
create table cs (cs_item_sk int not null, cs_order_number int not null, cs_sold_date_sk int, cs_qty int,
  cs_cost int, constraint cs_pk primary key (cs_item_sk, cs_order_number));
commit;
set term ^;
execute block as
  declare i int;
  declare j int;
begin
  -- 7300 days, 20 years of 365 days from 1990; a week is 7 days
  i = 1;
  while (i <= 7300) do
  begin
    insert into dd values (:i, (:i - 1) / 7 + 1, 1990 + (:i - 1) / 365, mod(:i - 1, 7));
    i = i + 1;
  end
  i = 1;
  while (i <= 300) do
  begin
    insert into it values (:i, iif(mod(:i, 10) < 3, 'Books', 'Other'));
    i = i + 1;
  end
  insert into wh values (1, 'first');
  insert into wh values (2, 'second');
  -- the inventory: the first day of every week, every item, one warehouse per item
  i = 1;
  while (i <= 7300) do
  begin
    j = 1;
    while (j <= 300) do
    begin
      insert into inv values (:i, :j, mod(:j, 2) + 1, mod(:i + :j, 50));
      j = j + 1;
    end
    i = i + 7;
  end
  -- 30 000 sales
  i = 1;
  while (i <= 30000) do
  begin
    insert into cs values (mod(:i, 300) + 1, :i, 1 + mod(:i * 7, 7300), mod(:i, 40) + 10, mod(:i, 100));
    i = i + 1;
  end
end^
set term ;^
commit;
set statistics index inv_pk;
set statistics index cs_pk;
commit;
set plan on;
select 'N01' q, count(*) c, sum(inv_qty) s from cs
join dd d1 on cs_sold_date_sk = d1.d_date_sk
join dd d2 on d1.d_week_seq = d2.d_week_seq
join inv on inv_date_sk = d2.d_date_sk and inv_item_sk = cs_item_sk
where cs_cost between 40 and 41 and d1.d_year = 1998;
select 'N02' q, count(*) c, sum(inv_qty) s from cs
join inv on cs_item_sk = inv_item_sk
join wh on w_wh_sk = inv_wh_sk
join it on i_item_sk = cs_item_sk
join dd d1 on cs_sold_date_sk = d1.d_date_sk
join dd d2 on inv_date_sk = d2.d_date_sk
where d1.d_week_seq = d2.d_week_seq and inv_qty < cs_qty
  and d1.d_year = 1998 and i_cat = 'Books' and cs_cost between 40 and 45;
select 'N03' q, count(*) c, sum(inv_qty) s from cs
join dd d1 on cs_sold_date_sk = d1.d_date_sk
join dd d2 on d1.d_week_seq is not distinct from d2.d_week_seq
join inv on inv_date_sk = d2.d_date_sk and inv_item_sk = cs_item_sk
where cs_cost between 40 and 41 and d1.d_year = 1998;
select 'N04' q, count(*) c, sum(inv_qty) s from cs
join dd d1 on cs_sold_date_sk = d1.d_date_sk
join dd d2 on d1.d_week_seq + 1 = d2.d_week_seq + 1
join inv on inv_date_sk = d2.d_date_sk and inv_item_sk = cs_item_sk
where cs_cost between 40 and 41 and d1.d_year = 1998;
select 'N05' q, count(*) c, sum(inv_qty) s from cs
join dd d1 on cs_sold_date_sk = d1.d_date_sk
join dd d2 on d1.d_week_seq = d2.d_week_seq
join inv on inv_date_sk = d2.d_date_sk and inv_item_sk = cs_item_sk
where cs_cost between 40 and 41 and d1.d_year = 1998 and d2.d_dow = 0;
select 'N06' q, count(*) c, count(i_item_sk) m from cs
join dd d1 on cs_sold_date_sk = d1.d_date_sk
join dd d2 on d1.d_week_seq = d2.d_week_seq
join inv on inv_date_sk = d2.d_date_sk and inv_item_sk = cs_item_sk
left join it on i_item_sk = inv_item_sk and i_cat = 'Books'
where cs_cost between 40 and 41 and d1.d_year = 1998;
commit;
drop database;
create database 'tsthedgedp' user SYSDBA default character set utf8;
create table dd (d_date_sk int not null primary key, d_week_seq int, d_year int, d_dow int);
create table it (i_item_sk int not null primary key, i_cat varchar(10));
create table wh (w_wh_sk int not null primary key, w_name varchar(20));
create table inv (inv_date_sk int not null, inv_item_sk int not null, inv_wh_sk int not null, inv_qty int,
  constraint inv_pk primary key (inv_date_sk, inv_item_sk, inv_wh_sk));
create table cs (cs_item_sk int not null, cs_order_number int not null, cs_sold_date_sk int, cs_qty int,
  cs_cost int, constraint cs_pk primary key (cs_item_sk, cs_order_number));
commit;
set term ^;
execute block as
  declare i int;
  declare j int;
begin
  -- 7300 days, 20 years of 365 days from 1990; a week is 7 days
  i = 1;
  while (i <= 7300) do
  begin
    insert into dd values (:i, (:i - 1) / 7 + 1, 1990 + (:i - 1) / 365, mod(:i - 1, 7));
    i = i + 1;
  end
  i = 1;
  while (i <= 300) do
  begin
    insert into it values (:i, iif(mod(:i, 10) < 3, 'Books', 'Other'));
    i = i + 1;
  end
  insert into wh values (1, 'first');
  insert into wh values (2, 'second');
  -- the inventory: the first day of every week, every item, one warehouse per item
  i = 1;
  while (i <= 7300) do
  begin
    j = 1;
    while (j <= 300) do
    begin
      insert into inv values (:i, :j, mod(:j, 2) + 1, mod(:i + :j, 50));
      j = j + 1;
    end
    i = i + 7;
  end
  -- 30 000 sales
  i = 1;
  while (i <= 30000) do
  begin
    insert into cs values (mod(:i, 300) + 1, :i, 1 + mod(:i * 7, 7300), mod(:i, 40) + 10, mod(:i, 100));
    i = i + 1;
  end
end^
set term ;^
commit;
set statistics index inv_pk;
set statistics index cs_pk;
commit;
set plan on;
select 'P01' q, count(*) c, sum(inv_qty) s from cs
join dd d1 on cs_sold_date_sk = d1.d_date_sk
join dd d2 on d1.d_week_seq = d2.d_week_seq
join inv on inv_date_sk = d2.d_date_sk and inv_item_sk = cs_item_sk
where cs_cost between 40 and 41 and d1.d_year = 1998;
select 'P02' q, count(*) c, sum(inv_qty) s from cs
join inv on cs_item_sk = inv_item_sk
join wh on w_wh_sk = inv_wh_sk
join it on i_item_sk = cs_item_sk
join dd d1 on cs_sold_date_sk = d1.d_date_sk
join dd d2 on inv_date_sk = d2.d_date_sk
where d1.d_week_seq = d2.d_week_seq and inv_qty < cs_qty
  and d1.d_year = 1998 and i_cat = 'Books' and cs_cost between 40 and 45;
commit;
drop database;
