set list on;
set explain on;
set stats on;
select FIRST 100 
   count(distinct ws_order_number) as "order count"
  ,sum(ws_ext_ship_cost) as "total shipping cost"
  ,sum(ws_net_profit) as "total net profit"
from
   web_sales ws1
  ,date_dim
  ,customer_address
  ,web_site
where
    d_date between '2000-6-01' and
           DATEADD(60 DAY TO CAST('2000-6-01' AS DATE))
and ws1.ws_ship_date_sk = d_date_sk
and ws1.ws_ship_addr_sk = ca_address_sk
and ca_state in ('IL','KY','NE'
            ,'PA' ,'VT' ,'WI')
and ws1.ws_web_site_sk = web_site_sk
and web_gmt_offset >= -7
and ws1.ws_list_price between 158 and 187
and ws1.ws_warehouse_sk is not null
and ws1.ws_order_number in (select ws2.ws_order_number from web_sales ws2
            group by ws2.ws_order_number having count(distinct ws2.ws_warehouse_sk) > 1)
and not exists(select *
               from web_returns wr1
               where ws1.ws_order_number = wr1.wr_order_number
               and wr1.wr_reason_sk in (18, 23, 26, 35, 74)
               )
order by count(distinct ws_order_number);
select FIRST 100 
   count(distinct ws_order_number) as "order count"
  ,sum(ws_ext_ship_cost) as "total shipping cost"
  ,sum(ws_net_profit) as "total net profit"
from
   web_sales ws1
  ,date_dim
  ,customer_address
  ,web_site
where
    d_date between '2000-6-01' and
           DATEADD(60 DAY TO CAST('2000-6-01' AS DATE))
and ws1.ws_ship_date_sk = d_date_sk
and ws1.ws_ship_addr_sk = ca_address_sk
and ca_state in ('IL','KY','NE'
            ,'PA' ,'VT' ,'WI')
and ws1.ws_web_site_sk = web_site_sk
and web_gmt_offset >= -7
and ws1.ws_list_price between 158 and 187
and ws1.ws_warehouse_sk is not null
and ws1.ws_order_number in (select ws2.ws_order_number from web_sales ws2
            group by ws2.ws_order_number having count(distinct ws2.ws_warehouse_sk) > 1)
and not exists(select *
               from web_returns wr1
               where ws1.ws_order_number = wr1.wr_order_number
               and wr1.wr_reason_sk in (18, 23, 26, 35, 74)
               )
order by count(distinct ws_order_number);
