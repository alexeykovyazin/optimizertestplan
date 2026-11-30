set bail off;
set list on;
set explain on;
set stats on;
-- M0: the shape of DSB 072 (the inner part)
select 'M0' q, count(*) c from cs
join inv on (cs_item_sk = inv_item_sk)
join wh on (w_warehouse_sk = inv_warehouse_sk)
join it on (i_item_sk = cs_item_sk)
join cd on (cs_cd = cd_demo_sk)
join hd on (cs_hd = hd_demo_sk)
join dd d1 on (cs_sold_date_sk = d1.d_date_sk)
join dd d2 on (inv_date_sk = d2.d_date_sk)
join dd d3 on (cs_ship_date_sk = d3.d_date_sk)
where d1.d_week_seq = d2.d_week_seq
  and inv_qty < cs_qty
  and d3.d_date > dateadd(3 day to d1.d_date)
  and hd_pot = '501-1000'
  and d1.d_year = 1998
  and cd_ms = 'M'
  and cd_dep between 0 and 2
  and i_cat in ('Books', 'Home', 'Shoes')
  and cs_cost between 40 and 60;
-- M1: three tables only: one sale, its week, the inventory of the item in that week
select 'M1' q, count(*) c from cs
join dd d1 on (cs_sold_date_sk = d1.d_date_sk)
join dd d2 on (d1.d_week_seq = d2.d_week_seq)
join inv on (inv_date_sk = d2.d_date_sk and inv_item_sk = cs_item_sk)
where cs_item_sk = 5 and cs_order_number between 1 and 50000;
-- M2: the same, the dates joined by the primary key (no hash join is needed)
select 'M2' q, count(*) c from cs
join dd d2 on (d2.d_date_sk = cs_sold_date_sk - mod(cs_sold_date_sk - 2415022 - 35770, 7))
join inv on (inv_date_sk = d2.d_date_sk and inv_item_sk = cs_item_sk)
where cs_item_sk = 5 and cs_order_number between 1 and 50000;
-- M3: M1 with more sales (one item in ten)
select 'M3' q, count(*) c from cs
join dd d1 on (cs_sold_date_sk = d1.d_date_sk)
join dd d2 on (d1.d_week_seq = d2.d_week_seq)
join inv on (inv_date_sk = d2.d_date_sk and inv_item_sk = cs_item_sk)
where cs_cost between 40 and 41 and d1.d_year = 1998;
