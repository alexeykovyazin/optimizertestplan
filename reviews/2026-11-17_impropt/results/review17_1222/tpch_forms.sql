set heading off;
select 'F1', count(*) from orders o where o.o_orderkey in (select l_orderkey from lineitem group by l_orderkey);
select 'F2', count(*) from orders o where o.o_orderkey in (select distinct l_orderkey from lineitem);
select 'F3', count(*) from orders o where o.o_orderkey in (select l_orderkey from lineitem group by l_orderkey having sum(l_quantity) > 300);
select 'F4', count(*) from orders o where o.o_orderkey in (select l_orderkey from lineitem where l_partkey < 500 group by l_orderkey having count(*) > 1);
set planonly on;
set explain on;
select 'F1', count(*) from orders o where o.o_orderkey in (select l_orderkey from lineitem group by l_orderkey);
select 'F2', count(*) from orders o where o.o_orderkey in (select distinct l_orderkey from lineitem);
select 'F3', count(*) from orders o where o.o_orderkey in (select l_orderkey from lineitem group by l_orderkey having sum(l_quantity) > 300);
select 'F4', count(*) from orders o where o.o_orderkey in (select l_orderkey from lineitem where l_partkey < 500 group by l_orderkey having count(*) > 1);
select
	c_name,
	c_custkey,
	o_orderkey,
	o_orderdate,
	o_totalprice,
	sum(l_quantity)
from
	customer,
	orders,
	lineitem
where
	o_orderkey in (
		select
			l_orderkey
		from
			lineitem
		group by
			l_orderkey having
				sum(l_quantity) > 312
	)
	and c_custkey = o_custkey
	and o_orderkey = l_orderkey
group by
	c_name,
	c_custkey,
	o_orderkey,
	o_orderdate,
	o_totalprice
order by
	o_totalprice desc,
	o_orderdate
