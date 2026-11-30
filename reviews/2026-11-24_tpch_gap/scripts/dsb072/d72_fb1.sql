set bail off;
set list on;
-- ===== the indices of the tables of DSB 072 =====
select trim(i.rdb$relation_name) tab, trim(i.rdb$index_name) idx, trim(s.rdb$field_name) fld, s.rdb$field_position pos,
  i.rdb$statistics sel
from rdb$indices i join rdb$index_segments s on s.rdb$index_name = i.rdb$index_name
where i.rdb$relation_name in ('CATALOG_SALES', 'INVENTORY', 'WAREHOUSE', 'ITEM', 'CUSTOMER_DEMOGRAPHICS',
  'HOUSEHOLD_DEMOGRAPHICS', 'DATE_DIM', 'PROMOTION', 'CATALOG_RETURNS')
order by 1, 2, 4;
-- ===== the real number of rows after every step of the reducing joins =====
select 'A1 catalog_sales, the cost filter' q, count(*) c from catalog_sales where cs_wholesale_cost between 40 and 60;
select 'A2 + d1 (year 1998)' q, count(*) c from catalog_sales join date_dim d1 on cs_sold_date_sk = d1.d_date_sk
  where cs_wholesale_cost between 40 and 60 and d1.d_year = 1998;
select 'A3 + household_demographics' q, count(*) c from catalog_sales join date_dim d1 on cs_sold_date_sk = d1.d_date_sk
  join household_demographics on cs_bill_hdemo_sk = hd_demo_sk
  where cs_wholesale_cost between 40 and 60 and d1.d_year = 1998 and hd_buy_potential = '501-1000';
select 'A4 + customer_demographics' q, count(*) c from catalog_sales join date_dim d1 on cs_sold_date_sk = d1.d_date_sk
  join household_demographics on cs_bill_hdemo_sk = hd_demo_sk join customer_demographics on cs_bill_cdemo_sk = cd_demo_sk
  where cs_wholesale_cost between 40 and 60 and d1.d_year = 1998 and hd_buy_potential = '501-1000'
    and cd_marital_status = 'M' and cd_dep_count between 0 and 2;
select 'A5 + item' q, count(*) c from catalog_sales join date_dim d1 on cs_sold_date_sk = d1.d_date_sk
  join household_demographics on cs_bill_hdemo_sk = hd_demo_sk join customer_demographics on cs_bill_cdemo_sk = cd_demo_sk
  join item on i_item_sk = cs_item_sk
  where cs_wholesale_cost between 40 and 60 and d1.d_year = 1998 and hd_buy_potential = '501-1000'
    and cd_marital_status = 'M' and cd_dep_count between 0 and 2 and i_category in ('Books', 'Home', 'Shoes');
select 'A6 + d3 (the ship date)' q, count(*) c from catalog_sales join date_dim d1 on cs_sold_date_sk = d1.d_date_sk
  join household_demographics on cs_bill_hdemo_sk = hd_demo_sk join customer_demographics on cs_bill_cdemo_sk = cd_demo_sk
  join item on i_item_sk = cs_item_sk join date_dim d3 on cs_ship_date_sk = d3.d_date_sk
  where cs_wholesale_cost between 40 and 60 and d1.d_year = 1998 and hd_buy_potential = '501-1000'
    and cd_marital_status = 'M' and cd_dep_count between 0 and 2 and i_category in ('Books', 'Home', 'Shoes')
    and d3.d_date > dateadd(3 day to d1.d_date);
select 'B1 inventory' q, count(*) c, count(distinct inv_date_sk) dates, count(distinct inv_warehouse_sk) wh from inventory;
select 'B2 inventory of the items of the three categories' q, count(*) c from inventory join item on i_item_sk = inv_item_sk
  where i_category in ('Books', 'Home', 'Shoes');
-- ===== the query as it is: the plan and the statistics =====
set explain on;
set stats on;
select 'V0 as written' q, count(*) c, sum(total_cnt) s from (
select FIRST 100  i_item_desc
      ,w_warehouse_name
      ,d1.d_week_seq
      ,sum(case when p_promo_sk is null then 1 else 0 end) no_promo
      ,sum(case when p_promo_sk is not null then 1 else 0 end) promo
      ,count(*) total_cnt
from catalog_sales
join inventory on (cs_item_sk = inv_item_sk)
join warehouse on (w_warehouse_sk=inv_warehouse_sk)
join item on (i_item_sk = cs_item_sk)
join customer_demographics on (cs_bill_cdemo_sk = cd_demo_sk)
join household_demographics on (cs_bill_hdemo_sk = hd_demo_sk)
join date_dim d1 on (cs_sold_date_sk = d1.d_date_sk)
join date_dim d2 on (inv_date_sk = d2.d_date_sk)
join date_dim d3 on (cs_ship_date_sk = d3.d_date_sk)
left outer join promotion on (cs_promo_sk=p_promo_sk)
left outer join catalog_returns on (cr_item_sk = cs_item_sk and cr_order_number = cs_order_number)
where d1.d_week_seq = d2.d_week_seq
  and inv_quantity_on_hand < cs_quantity
  and d3.d_date > DATEADD(3 DAY TO d1.d_date)
  and hd_buy_potential = '501-1000'
  and d1.d_year = 1998
  and cd_marital_status = 'M'
  and cd_dep_count between 0 and 2
  and i_category IN ('Books', 'Home', 'Shoes')
  and cs_wholesale_cost BETWEEN 40 AND 60
group by i_item_desc,w_warehouse_name,d1.d_week_seq
order by total_cnt desc, i_item_desc, w_warehouse_name, d_week_seq
) t;
-- ===== the order of PostgreSQL by an explicit plan: the sales first, the inventory by its primary key =====
select 'V1 explicit plan' q, count(*) c, sum(total_cnt) s from (
select FIRST 100  i_item_desc
      ,w_warehouse_name
      ,d1.d_week_seq
      ,sum(case when p_promo_sk is null then 1 else 0 end) no_promo
      ,sum(case when p_promo_sk is not null then 1 else 0 end) promo
      ,count(*) total_cnt
from catalog_sales
join inventory on (cs_item_sk = inv_item_sk)
join warehouse on (w_warehouse_sk=inv_warehouse_sk)
join item on (i_item_sk = cs_item_sk)
join customer_demographics on (cs_bill_cdemo_sk = cd_demo_sk)
join household_demographics on (cs_bill_hdemo_sk = hd_demo_sk)
join date_dim d1 on (cs_sold_date_sk = d1.d_date_sk)
join date_dim d2 on (inv_date_sk = d2.d_date_sk)
join date_dim d3 on (cs_ship_date_sk = d3.d_date_sk)
left outer join promotion on (cs_promo_sk=p_promo_sk)
left outer join catalog_returns on (cr_item_sk = cs_item_sk and cr_order_number = cs_order_number)
where d1.d_week_seq = d2.d_week_seq
  and inv_quantity_on_hand < cs_quantity
  and d3.d_date > DATEADD(3 DAY TO d1.d_date)
  and hd_buy_potential = '501-1000'
  and d1.d_year = 1998
  and cd_marital_status = 'M'
  and cd_dep_count between 0 and 2
  and i_category IN ('Books', 'Home', 'Shoes')
  and cs_wholesale_cost BETWEEN 40 AND 60
group by i_item_desc,w_warehouse_name,d1.d_week_seq
plan sort (join (join (join (hash (hash (hash (hash (catalog_sales natural, d1 natural), household_demographics natural), item natural), d2 natural),
  customer_demographics index (customer_demographics_pk), d3 index (date_dim_pk), inventory index (inventory_pk),
  warehouse index (warehouse_pk)), promotion index (promotion_pk)), catalog_returns index (catalog_returns_pk)))
order by total_cnt desc, i_item_desc, w_warehouse_name, d_week_seq
) t;
-- ===== the same order without a plan: the inventory joined by LEFT JOIN LATERAL cannot go first =====
select 'V2 sales first, written as a derived table' q, count(*) c, sum(total_cnt) s from (
select FIRST 100  i_item_desc
      ,w_warehouse_name
      ,s.d_week_seq
      ,sum(case when p_promo_sk is null then 1 else 0 end) no_promo
      ,sum(case when p_promo_sk is not null then 1 else 0 end) promo
      ,count(*) total_cnt
from (select first 2000000000 cs_item_sk, cs_order_number, cs_promo_sk, cs_quantity, i_item_desc, d1.d_week_seq
      from catalog_sales
      join item on (i_item_sk = cs_item_sk)
      join customer_demographics on (cs_bill_cdemo_sk = cd_demo_sk)
      join household_demographics on (cs_bill_hdemo_sk = hd_demo_sk)
      join date_dim d1 on (cs_sold_date_sk = d1.d_date_sk)
      join date_dim d3 on (cs_ship_date_sk = d3.d_date_sk)
      where d3.d_date > DATEADD(3 DAY TO d1.d_date)
        and hd_buy_potential = '501-1000'
        and d1.d_year = 1998
        and cd_marital_status = 'M'
        and cd_dep_count between 0 and 2
        and i_category IN ('Books', 'Home', 'Shoes')
        and cs_wholesale_cost BETWEEN 40 AND 60) s
join date_dim d2 on (d2.d_week_seq = s.d_week_seq)
join inventory on (inv_date_sk = d2.d_date_sk and inv_item_sk = s.cs_item_sk)
join warehouse on (w_warehouse_sk=inv_warehouse_sk)
left outer join promotion on (s.cs_promo_sk=p_promo_sk)
left outer join catalog_returns on (cr_item_sk = s.cs_item_sk and cr_order_number = s.cs_order_number)
where inv_quantity_on_hand < s.cs_quantity
group by i_item_desc,w_warehouse_name,s.d_week_seq
order by total_cnt desc, i_item_desc, w_warehouse_name, d_week_seq
) t;
