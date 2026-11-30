set bail off;
set list on;
-- E1: the same queries M0 and M3 after an index on the week number makes D2 reachable from D1
create index dd_week on dd (d_week_seq);
commit;
set explain on;
set stats on;
select 'E1-M0' q, count(*) c from cs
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
select 'E1-M3' q, count(*) c from cs
join dd d1 on (cs_sold_date_sk = d1.d_date_sk)
join dd d2 on (d1.d_week_seq = d2.d_week_seq)
join inv on (inv_date_sk = d2.d_date_sk and inv_item_sk = cs_item_sk)
where cs_cost between 40 and 41 and d1.d_year = 1998;
-- E2: the index is there, but the week equality is hidden from it (+0): D2 is again not reachable from D1
select 'E2-M3 no index on the week' q, count(*) c from cs
join dd d1 on (cs_sold_date_sk = d1.d_date_sk)
join dd d2 on (d1.d_week_seq = d2.d_week_seq + 0)
join inv on (inv_date_sk = d2.d_date_sk and inv_item_sk = cs_item_sk)
where cs_cost between 40 and 41 and d1.d_year = 1998;
set explain off;
set stats off;
drop index dd_week;
commit;
