set bail off;
create database 'DBFILE' user SYSDBA page_size 8192 default character set utf8;
create table dd (d_date_sk int not null primary key, d_week_seq int, d_year int, d_date date);
create table inv (inv_date_sk int not null, inv_item_sk int not null, inv_warehouse_sk int not null, inv_qty int,
  constraint inv_pk primary key (inv_date_sk, inv_item_sk, inv_warehouse_sk));
create table cs (cs_item_sk int not null, cs_order_number int not null, cs_sold_date_sk int, cs_ship_date_sk int, cs_qty int,
  cs_cost numeric(7,2), cs_hd int, cs_cd int, constraint cs_pk primary key (cs_item_sk, cs_order_number));
create table hd (hd_demo_sk int not null primary key, hd_pot varchar(15));
create table cd (cd_demo_sk int not null primary key, cd_ms char(1), cd_dep int);
create table it (i_item_sk int not null primary key, i_cat varchar(20), i_desc varchar(100));
create table wh (w_warehouse_sk int not null primary key, w_name varchar(20));
commit;
set term ^;
execute block as
  declare i int;
  declare h int;
  declare d int;
begin
  -- 73049 dates: the key from 2415022, 365 days a year from 1900
  i = 0;
  while (i < 73049) do
  begin
    insert into dd values (2415022 + :i, :i / 7 + 1, 1900 + :i / 365, dateadd(:i day to date '1900-01-02'));
    i = i + 1;
  end
  i = 1;
  while (i <= 7200) do
  begin
    insert into hd values (:i, iif(mod(:i, 6) = 0, '501-1000', iif(mod(:i, 6) = 1, '0-500', 'other')));
    i = i + 1;
  end
  i = 1;
  while (i <= 200000) do
  begin
    insert into cd values (:i, iif(mod(:i, 5) = 0, 'M', 'S'), mod(:i, 7));
    i = i + 1;
  end
  i = 1;
  while (i <= 3000) do
  begin
    insert into it values (:i, iif(mod(:i, 10) < 4, iif(mod(:i, 10) = 0, 'Books', iif(mod(:i, 10) = 1, 'Home', 'Shoes')), 'Other'), 'item ' || :i);
    i = i + 1;
  end
  i = 1;
  while (i <= 5) do
  begin
    insert into wh values (:i, 'warehouse ' || :i);
    i = i + 1;
  end
end^
execute block as
  declare i int;
  declare w int;
  declare d int;
  declare h int;
begin
  -- the inventory: 261 weekly dates of 1998 - 2002 (the year 1998 starts at the day 35770), 3000 items, 5 warehouses
  d = 0;
  while (d < 261) do
  begin
    i = 1;
    while (i <= 3000) do
    begin
      w = 1;
      while (w <= 5) do
      begin
        insert into inv values (2415022 + 35770 + :d * 7, :i, :w, mod(:i * 31 + :d * 7 + :w, 1000));
        w = w + 1;
      end
      i = i + 1;
    end
    d = d + 1;
  end
end^
execute block as
  declare i int;
  declare h int;
begin
  -- the sales: 5 years from 1998, 300 000 rows
  i = 1;
  while (i <= 300000) do
  begin
    h = mod(i * 7919 + 13, 100003);
    insert into cs values (mod(:h, 3000) + 1, :i, 2415022 + 35770 + mod(:h, 1826), 2415022 + 35770 + mod(:h, 1826) + mod(:i, 10),
      mod(:h, 100) + 1, mod(:h, 10000) / 100.00, mod(:h, 7200) + 1, mod(:h * 3, 200000) + 1);
    i = i + 1;
  end
end^
set term ;^
commit;
set statistics index inv_pk;
set statistics index cs_pk;
commit;
select count(*) from inv;
