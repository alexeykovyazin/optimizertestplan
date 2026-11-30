set bail off;
set list on;
-- ===== a LEFT JOIN inside a lateral derived table or a sub-query; its ON refers to a stream of the parent query =====
select 'LT01' q, count(*) c, sum(x.c1) s from u cross join lateral (select count(*) c1 from p left join c on c.k = p.k and c.x > u.j) x;
select 'LT02' q, count(*) c, sum(x.c1) s, sum(x.m1) m from u cross join lateral (select count(*) c1, count(d.id) m1 from p left join d on d.k = p.k and d.j = u.j) x;
select 'LT03' q, count(*) c, sum(x.c1) s, sum(x.m1) m from u cross join lateral (select count(*) c1, count(d.id) m1 from p left join d on d.k = p.k and d.x - p.x > u.j) x;
select 'LT04' q, count(*) c, sum(x.c1) s, sum(x.m1) m from u cross join lateral (select count(*) c1, count(c.id) m1 from p left join c on c.k = u.id and c.id = p.id) x;
select 'LT05' q, count(*) c, sum(x.c1) s, sum(x.m1) m from u cross join lateral (select count(*) c1, count(c.id) m1 from p left join c on c.k = p.k and c.j = u.j join d on d.id = p.id where d.x = 1) x;
select 'LT06' q, count(*) c, sum(x.c1) s, sum(x.m1) m from u cross join lateral (select count(*) c1, count(c.id) m1 from p left join c on c.k = p.k and c.j = u.j join d on d.id = p.id where d.j = u.j) x;
select 'LT07' q, count(*) c, sum(x.pid) s, sum(x.cid) m, count(x.cid) cm from u cross join lateral (select first 3 p.id pid, c.id cid from p left join c on c.id = p.id + u.id and c.j = u.j order by p.id) x;
select 'LT08' q, count(*) c, sum(x.pid) s, sum(x.cid) m, count(x.cid) cm from u cross join lateral (select p.id pid, c.id cid from p left join c on c.id = p.id + u.id and c.j = u.j where p.id < 20) x;
select 'LT09' q, count(*) c, sum(x.pid) s, sum(x.cid) m, count(x.cid) cm from u join lateral (select p.id pid, c.id cid from p left join c on c.id = p.id + u.id and c.j = u.j where p.id < 20) x on x.pid = u.id;
select 'LT10' q, count(*) c, sum(x.pid) s, sum(x.cid) m, count(x.cid) cm from u left join lateral (select p.id pid, c.id cid from p left join c on c.id = p.id and c.j = u.j where p.id = u.id) x on 1 = 1;
select 'LT11' q, count(*) c, sum(x.c1) s, sum(x.m1) m from u join d on d.id = u.id cross join lateral (select count(*) c1, count(c.id) m1 from p left join c on c.k = p.k and c.j = u.j and c.x = d.x where p.id < 300) x;
select 'LT12' q, count(*) c, sum(x.c1) s, sum(x.m1) m from u join d on d.id = u.id cross join lateral (select count(*) c1, count(c.id) m1 from p left join c on c.k = p.k and c.x = d.x where p.id < 300) x;
select 'LT13' q, count(*) c, sum(x.c1) s, sum(x.m1) m from u cross join lateral (select count(*) c1, count(n.id) m1 from p left join (select id, k, j from c where x <> 0) n on n.k = p.k and n.j = u.j where p.id < 300) x;
select 'LT14' q, count(*) c, sum(x.c1) s, sum(x.m1) m from u cross join lateral (select count(*) c1, count(n.k) m1 from p left join (select k, count(*) cnt from c group by k) n on n.k = p.k and n.cnt > u.id + 60 where p.id < 300) x;
select 'LT15' q, count(*) c, sum(x.c1) s, sum(x.m1) m from u cross join lateral (select count(*) c1, count(c.id) m1 from p left join c on c.k = p.k and exists (select 1 from t3 where t3.id = c.id and t3.a > u.j) where p.id < 300) x;
select 'LT16' q, count(*) c, sum((select count(c.id) from p left join c on c.k = p.k and c.x - p.x > u.j)) s from u;
select 'LT17' q, count(*) c, sum((select count(*) from p left join c on c.k = p.k and c.j = u.j where c.id is null)) s from u;
select 'LT18' q, count(*) c, sum(u.id) s from u where exists (select 1 from p left join c on c.k = p.k and c.j = u.j where p.id = u.id and c.id is null);
select 'LT19' q, count(*) c, sum(u.id) s from u where u.id in (select p.id from p left join c on c.k = p.k and c.j = u.j join d on d.id = p.id where c.id is not null);
select 'LT20' q, count(*) c, sum(v.n) s from (select u.id, (select count(c.id) from p left join c on c.k = p.k and c.j = u.j join d on d.id = p.id where d.x = 1) n from u) v;
-- ===== a sub-query with a lifted LEFT JOIN refers to the null-supplying side of the parent query =====
select 'LN01' q, count(*) c, count(c.id) cn, sum(c.id) sn from p left join c on c.k = p.k join d on d.id = p.id
  where (select count(t3.id) from u left join t3 on t3.id = u.id and t3.a = c.x where u.id < 20) > 1 and p.id < 400;
select 'LN02' q, count(*) c, count(c.id) cn, sum(c.id) sn from p left join c on c.k = p.k join d on d.id = p.id
  where (select count(t3.id) from u left join t3 on t3.id = u.id and t3.a is not distinct from c.x where u.id < 20) = 0 and p.id < 400;
select 'LN03' q, count(*) c, count(c.id) cn, sum(c.id) sn from p left join c on c.k = p.k join d on d.id = p.id
  where exists (select 1 from u left join t3 on t3.id = u.id and t3.a = c.x join e on 1 = 0 where u.id < 20) or p.id < 100;
select 'LN04' q, count(*) c, count(c.id) cn, sum(c.id) sn, sum((select count(t3.id) from u left join t3 on t3.id = u.id and t3.a = c.x where u.id < 20)) s
  from p left join c on c.k = p.k join d on d.id = p.id where d.x = 1 and p.id < 400;
select 'LN05' q, count(*) c, count(c.id) cn, sum(c.id) sn, sum(x.n) s from p left join c on c.k = p.k and c.id < 200 join d on d.id = p.id
  cross join lateral (select count(t3.id) n from u left join t3 on t3.id = u.id and t3.a = c.x where u.id < 20) x where d.x = 1 and p.id < 400;
select 'LN06' q, count(*) c, count(c.id) cn, sum(c.id) sn, sum(x.n) s from p left join c on c.k = p.k and c.id < 200 join d on d.id = p.id
  cross join lateral (select count(t3.id) n from u left join t3 on t3.id = u.id and t3.a = p.x where u.id < 20) x where d.x = 1 and p.id < 400;
select 'LN07' q, count(*) c, count(c.id) cn, sum(c.id) sn from p left join c on c.k = p.k and c.id < 200 join d on d.id = p.id
  where coalesce(c.x, 1) in (select t3.a from u left join t3 on t3.id = u.id and t3.b = coalesce(c.j, 3)) and p.id < 400;
select 'LN08' q, count(*) c, count(c.id) cn, sum(c.id) sn from p left join c on c.k = p.k and c.id < 200 join d on d.id = p.id
  where (select count(*) from u left join t3 on t3.id = u.id and t3.a = c.x where u.id < 20) between 10 and 10 and p.id < 400;
