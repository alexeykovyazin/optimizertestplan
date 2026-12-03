"""cap_mk.py <out dir> - writes the isql scripts of the job cap.cmd (the check of the 16 MB limit of the grouped
pass of a sub-query on TPC-H Q17 and Q20).
cap_v17_<N>.sql: Q17 where the sub-query has "l_partkey <= N * 1000": the grouped pass gives N thousand groups.
cap_q17.sql, cap_q20.sql: the queries as they are. cap_rw17.sql, cap_rw20.sql: the same queries written as a
join with a derived table with GROUP BY (the reference of the result and of the time).
Every script prints the plan, the statistics with the records read per table and the peak of the memory of the
attachment."""
import io
import os
import sys

HEAD = """set list on;
set statement timeout 600 second;
select rdb$get_context('SYSTEM', 'ENGINE_VERSION') ver, current_timestamp ts from rdb$database;
set plan on;
set stats on;
set per_table_stats on;
"""

TAIL = """
set plan off;
set stats off;
set per_table_stats off;
select m.mon$max_memory_used max_used, m.mon$max_memory_allocated max_allocated, current_timestamp ts
  from mon$memory_usage m join mon$attachments a on a.mon$stat_id = m.mon$stat_id
  where a.mon$attachment_id = current_connection and m.mon$stat_group = 1;
"""

Q17 = """select sum(l_extendedprice) / 7.0 as avg_yearly
from lineitem, part
where p_partkey = l_partkey and p_brand = 'Brand#21' and p_container = 'WRAP CASE'
  and l_quantity < (select 0.2 * avg(l_quantity) from lineitem where l_partkey = p_partkey%s);
"""

RW17 = """select sum(l_extendedprice) / 7.0 as avg_yearly
from lineitem, part,
  (select l_partkey as t_partkey, 0.2 * avg(l_quantity) as t_avg from lineitem group by l_partkey) t
where p_partkey = l_partkey and p_brand = 'Brand#21' and p_container = 'WRAP CASE'
  and t.t_partkey = p_partkey and l_quantity < t.t_avg;
"""

Q20 = """select s_name, s_address
from supplier, nation
where s_suppkey in (
    select ps_suppkey from partsupp
    where ps_partkey in (select p_partkey from part where p_name like 'medium%')
      and ps_availqty > (
        select 0.5 * sum(l_quantity) from lineitem
        where l_partkey = ps_partkey and l_suppkey = ps_suppkey
          and l_shipdate >= cast('1997-01-01' as date)
          and l_shipdate < dateadd(1 year to cast('1997-01-01' as date))))
  and s_nationkey = n_nationkey and n_name = 'CHINA'
order by s_name;
"""

RW20 = """select s_name, s_address
from supplier, nation
where s_suppkey in (
    select ps_suppkey
    from partsupp,
      (select l_partkey as t_partkey, l_suppkey as t_suppkey, 0.5 * sum(l_quantity) as t_qty
       from lineitem
       where l_shipdate >= cast('1997-01-01' as date) and l_shipdate < cast('1998-01-01' as date)
       group by l_partkey, l_suppkey) t
    where ps_partkey in (select p_partkey from part where p_name like 'medium%')
      and t.t_partkey = ps_partkey and t.t_suppkey = ps_suppkey and ps_availqty > t.t_qty)
  and s_nationkey = n_nationkey and n_name = 'CHINA'
order by s_name;
"""


def main():
    out = sys.argv[1]
    files = {'q17': Q17 % '', 'rw17': RW17, 'q20': Q20, 'rw20': RW20}
    for n in (160, 166, 167, 172, 190):
        files['v17_%d' % n] = Q17 % (' and l_partkey <= %d' % (n * 1000))
    for name, sql in files.items():
        path = os.path.join(out, 'cap_%s.sql' % name)
        io.open(path, 'w', encoding='utf-8', newline='\n').write(HEAD + sql + TAIL)
        print(path)


if __name__ == '__main__':
    main()
