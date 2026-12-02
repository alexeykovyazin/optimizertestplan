set list on;
set explain on;
set stats on;
with customer_total_return as
(select sr_customer_sk as ctr_customer_sk
,sr_store_sk as ctr_store_sk
,sr_reason_sk as ctr_reason_sk
,sum(SR_FEE) as ctr_total_return
from store_returns
,date_dim
where sr_returned_date_sk = d_date_sk
and d_year =1999
and sr_return_amt / sr_return_quantity between 195 and 254
group by sr_customer_sk
,sr_store_sk, sr_reason_sk)
 select FIRST 100  c_customer_id
from customer_total_return ctr1
,(select ctr_store_sk as a_store_sk, avg(ctr_total_return)*1.2 as lim from customer_total_return group by ctr_store_sk) sa
,store
,customer
,customer_demographics
where ctr1.ctr_total_return > sa.lim
and sa.a_store_sk = ctr1.ctr_store_sk
and ctr1.ctr_reason_sk BETWEEN 4 AND 7
and s_store_sk = ctr1.ctr_store_sk
and s_state IN ('IL', 'MN', 'TN')
and ctr1.ctr_customer_sk = c_customer_sk
and c_current_cdemo_sk = cd_demo_sk
and cd_marital_status IN ('W', 'S')
and cd_education_status IN ('Unknown', 'Unknown')
and cd_gender = 'F'
and c_birth_month = 4
and c_birth_year BETWEEN 1987 AND 1993
order by c_customer_id;
with customer_total_return as
(select sr_customer_sk as ctr_customer_sk
,sr_store_sk as ctr_store_sk
,sr_reason_sk as ctr_reason_sk
,sum(SR_FEE) as ctr_total_return
from store_returns
,date_dim
where sr_returned_date_sk = d_date_sk
and d_year =1999
and sr_return_amt / sr_return_quantity between 195 and 254
group by sr_customer_sk
,sr_store_sk, sr_reason_sk)
 select FIRST 100  c_customer_id
from customer_total_return ctr1
,(select ctr_store_sk as a_store_sk, avg(ctr_total_return)*1.2 as lim from customer_total_return group by ctr_store_sk) sa
,store
,customer
,customer_demographics
where ctr1.ctr_total_return > sa.lim
and sa.a_store_sk = ctr1.ctr_store_sk
and ctr1.ctr_reason_sk BETWEEN 4 AND 7
and s_store_sk = ctr1.ctr_store_sk
and s_state IN ('IL', 'MN', 'TN')
and ctr1.ctr_customer_sk = c_customer_sk
and c_current_cdemo_sk = cd_demo_sk
and cd_marital_status IN ('W', 'S')
and cd_education_status IN ('Unknown', 'Unknown')
and cd_gender = 'F'
and c_birth_month = 4
and c_birth_year BETWEEN 1987 AND 1993
order by c_customer_id;
