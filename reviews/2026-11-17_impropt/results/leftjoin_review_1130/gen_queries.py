"""gen_queries.py <out.sql> - the queries of the LEFT JOIN review. Every query prints its label and aggregates over
the rows (the count, the count of the matched rows, the sums of both sides and a mixed sum), so two builds are
compared by the label. Tables: see lj_setup.sql."""
import sys

out = ["set bail off;", "set list on;"]
num = [0]


def agg(o, n, nx=None, nj=None):
    nx = nx or (n + ".x")
    nj = nj or (n + ".j")
    return ("count(*) c, count(%s.id) cn, sum(%s.id) so, sum(%s.id) sn, "
            "sum(cast(coalesce(%s, 7) as bigint) * (%s.x + 1) + coalesce(%s, -3)) h" % (n, o, n, nx, o, nj))


def w(frm, o="p", n="c", nx=None, nj=None):
    """A join in the standard wrapper."""
    num[0] += 1
    out.append("select 'LJ%03d' q, %s from %s;" % (num[0], agg(o, n, nx, nj), frm))


def wu(frm, o="p", n="u"):
    """The null-supplying side is U (no column X)."""
    w(frm, o, n, nx=n + ".j", nj=n + ".id")


def raw(sql):
    """A whole statement; %L is the label."""
    num[0] += 1
    out.append(sql.replace("%L", "'LJ%03d'" % num[0]))


def sect(name):
    out.append("-- ===== %s =====" % name)


sect("the basic forms: a LEFT JOIN, then an inner join")
w("p left join c on c.k = p.k join d on d.id = p.id where d.x = 1")
w("p left join c on c.k = p.k join d on d.id = p.id where d.id < 50")
w("p left join c on c.k = p.k join d on d.id = p.id")
w("p left join d on d.k = p.k join c on c.id = p.id where c.x = 1", n="d")
w("p left join d on d.k = p.k join c on c.id = p.id where c.id between 100 and 140", n="d")
wu("p left join u on u.id = p.k join c on c.id = p.id")
wu("p left join u on u.id = p.k join c on c.id = p.id where c.x = 2")
w("p left join e on e.k = p.k join c on c.id = p.id", n="e")
w("e left join c on c.k = e.k join p on p.id = e.id", o="e")
w("p left join c on c.k = p.k join e on e.id = p.id")
w("p left join c on c.k = p.k, d where d.id = p.id and d.x = 1")
w("d join p on p.id = d.id left join c on c.k = p.k where d.x = 1")
w("d join (p left join c on c.k = p.k) on d.id = p.id where d.x = 1")
w("d, p left join c on c.k = p.k where d.id = p.id and d.x = 1")
w("c right join p on c.k = p.k join d on d.id = p.id where d.x = 1")
w("p left join c on c.k = p.k join d on d.k = p.k where d.id < 40 and p.id < 300")
w("p left join c on c.k = p.k join u on u.id = p.k")
w("p left join c on c.k = p.k join u on u.j = p.j where u.id > 40 and p.id < 200")
w("p left join c on c.id = p.id join d on d.id = p.id where d.k = 4")
w("p left join c on c.id = p.k join d on d.k = p.k where d.id < 100")

sect("the ON condition")
wu("p left join u on 1 = 1 join c on c.id = p.id where c.id < 30")
wu("p left join u on 1 = 0 join c on c.id = p.id where c.id < 300")
wu("p left join u on u.id < p.k join c on c.id = p.id where c.id < 100")
wu("p left join u on u.id = p.k or u.j = p.j join c on c.id = p.id where c.id < 200")
w("p left join c on c.k = p.k and c.j = p.j join d on d.id = p.id where d.x = 2")
wu("p left join u on u.j is not distinct from p.j join c on c.id = p.id where c.id < 200")
wu("p left join u on u.id is not distinct from p.k join c on c.id = p.id where c.x = 1")
w("p left join c on c.k = p.k and c.x = 1 join d on d.id = p.id where d.x = 1")
w("p left join c on c.k = p.k and p.x = 1 join d on d.id = p.id")
w("p left join c on c.k = p.k and p.x = 1 join d on d.id = p.id where d.x = 1")
wu("p left join u on p.x = 1 join d on d.id = p.id where d.id < 100")
wu("p left join u on p.x = 1 and u.id = p.k join d on d.id = p.id where d.id < 500")
w("p left join c on c.k = p.k and p.k > 30 join d on d.id = p.id where d.x <> 1")
w("p left join c on c.k = p.k and c.k > 30 join d on d.id = p.id where d.x <> 1")
w("p left join c on c.k = p.k and c.j is null join d on d.id = p.id where d.x <> 1")
w("p left join c on c.k = p.k and p.j is null join d on d.id = p.id where d.x <> 1")
w("p left join c on c.k = p.k and (c.x = 1 or p.x = 2) join d on d.id = p.id where d.x = 1")
w("p left join c on c.k = p.k + 1 join d on d.id = p.id where d.x = 1")
w("p left join c on c.k + 0 = p.k join d on d.id = p.id where d.x = 1")
w("p left join c on c.k = p.k and c.id = p.id join d on d.id = p.id where d.x = 1")
w("p left join c on c.k in (p.k, p.j) join d on d.id = p.id where d.id < 300")
w("p left join c on c.k between p.k and p.k + 1 join d on d.id = p.id where d.id < 300")
w("p left join c on c.k = p.k and c.id in (select u.id from u) join d on d.id = p.id where d.x = 1")
w("p left join c on c.k = p.k and exists (select 1 from u where u.id = c.j + p.x) join d on d.id = p.id where d.x = 1")
w("p left join c on c.k = (select max(u.id) from u where u.j = p.j) join d on d.id = p.id where d.x = 1")
w("p left join c on c.k = p.k and p.id in (select u.id from u) join d on d.id = p.id where d.x = 1")
w("p left join c on c.k = p.k and c.k = p.j join d on d.id = p.id")
w("p left join c on c.k = p.k and c.k = 4 join d on d.id = p.id")
w("p left join c on c.k = p.k and p.k = 4 join d on d.id = p.id")
wu("p left join u on u.id = p.k and u.j = 1 join d on d.id = p.id where d.x = 1")
wu("p left join u on u.id = p.k and u.j is null join d on d.id = p.id where d.x = 1")
wu("p left join u on u.id = p.n join d on d.id = p.id where d.x = 1")
wu("p left join u on coalesce(u.id, 0) = p.k join d on d.id = p.id where d.x = 1")

sect("a WHERE over the preserved side reaches the step")
w("p left join c on c.k = p.k join d on d.id = p.id where p.k in (2, 4, 5)")
w("p left join c on c.k = p.k join d on d.id = p.id where p.k between 10 and 13")
w("p left join c on c.k = p.k join d on d.id = p.id where p.k is null")
w("p left join c on c.k = p.k join d on d.id = p.id where p.k = 4 or p.k = 7")
w("p left join c on c.k = p.k join d on d.id = p.id where p.k = 4 or p.k is null")
w("p left join c on c.k = p.k join d on d.id = p.id where p.k > 55")
w("p left join c on c.k = p.k join d on d.id = p.id where p.k <> 4 and d.id < 300")
w("p left join c on c.k = p.k join d on d.id = p.id where p.k in (2, null, 4)")
w("p left join c on c.k = p.k join d on d.id = p.id where p.k not in (2, 4) and d.id < 300")
w("p left join c on c.k = p.k join d on d.id = p.id where p.k is not distinct from 4")
w("p left join c on c.k = p.k join d on d.id = p.id where p.k is distinct from 4 and d.id < 200")
w("p left join c on c.k = p.k join d on d.id = p.id where coalesce(p.k, 4) = 4")
w("p left join c on c.k = p.k join d on d.id = p.id where p.k = d.k")
w("p left join c on c.k = p.k join d on d.id = p.id where p.k = d.x + 3")
w("p left join c on c.k = p.k join d on d.id = p.id where p.k in (select u.id from u where u.j = 1)")
w("p left join c on c.k is not distinct from p.k join d on d.id = p.id where p.k in (4, 6) or p.k is null and d.id < 100")
w("p left join c on c.k = p.k or c.j = p.j join d on d.id = p.id where p.k = 4 and d.id < 400")
w("p left join c on c.n = p.k join d on d.id = p.id where p.k in (2, 4, 5)")
w("p left join c on c.k = p.n join d on d.id = p.id where p.n in (2, 4.5, 6)")
w("p left join c on c.k = p.n join d on d.id = p.id where p.n < 4.6")
w("p left join c on c.k = p.n join d on d.id = p.id where p.n between 3.5 and 6.5")
sect("the keys of different collations")
w("p left join d on d.s = p.ci join c on c.id = p.id where p.ci = 'a' and c.id < 200", n="d")
w("p left join d on d.ci = p.s join c on c.id = p.id where p.s = 'a' and c.id < 200", n="d")
w("p left join d on d.s = p.ci join c on c.id = p.id where p.ci in ('A', 'c') and c.id < 200", n="d")
w("p left join d on d.s = p.s join c on c.id = p.id where p.s = 'b' and c.id < 200", n="d")
w("p left join d on d.s = p.s join c on c.id = p.id where p.s = 'b ' and c.id < 200", n="d")
w("p left join d on d.ci = p.ci join c on c.id = p.id where p.ci = 'A' and c.id < 200", n="d")
w("p left join d on d.s = p.ci join c on c.id = p.id where p.ci starting with 'a' and c.id < 200", n="d")
w("p left join d on d.s = p.ci join c on c.id = p.id where p.ci like 'A%' and c.id < 200", n="d")
w("p left join d on d.s = p.ci join c on c.id = p.id where p.ci between 'a' and 'b' and c.id < 200", n="d")
w("p left join d on d.s = p.ci join c on c.id = p.id where p.ci > 'A' and c.id < 200", n="d")
w("p left join d on d.s = p.ci join c on c.id = p.id where c.id < 200", n="d")
w("p left join d on d.ci = p.s join c on c.id = p.id where c.id < 200", n="d")

sect("a WHERE over the null-supplying side (the join is not moved or becomes inner)")
w("p left join c on c.k = p.k join d on d.id = p.id where c.x = 1 and d.x = 1")
w("p left join c on c.k = p.k join d on d.id = p.id where c.id is null")
w("p left join c on c.k = p.k join d on d.id = p.id where c.id is null and d.x = 1")
w("p left join c on c.k = p.k join d on d.id = p.id where coalesce(c.x, 0) = 0 and d.x = 1")
w("p left join c on c.k = p.k join d on d.id = p.id where c.x = 1 or d.x = 1")
w("p left join c on c.k = p.k join d on d.id = p.id where c.x is distinct from 1 and d.id < 300")
w("p left join c on c.k = p.k join d on d.id = c.id where d.x = 1")
w("p left join c on c.k = p.k join d on d.id = coalesce(c.id, p.id) where d.x = 1")
w("p left join c on c.k = p.k join d on d.id = p.id and d.j is not distinct from c.j where p.id < 500")
w("p left join c on c.k = p.k join d on d.id = p.id and (c.id is null or d.x = 1)")
w("p left join c on c.k = p.k join d on d.id = p.id where exists (select 1 from u where u.id = c.j)")
w("p left join c on c.k = p.k join d on d.id = p.id where not exists (select 1 from u where u.id = c.j) and d.x = 1")
w("p left join c on c.k = p.k join d on d.id = p.id where coalesce(c.j, 2) in (select u.id from u) and d.x = 1")
w("p left join c on c.k = p.k join d on d.id = p.id where (select count(*) from u where u.id = c.j) = 0 and d.x = 1")

sect("sub-queries of the WHERE over the preserved side (semi- and anti-joins)")
w("p left join c on c.k = p.k join d on d.id = p.id where exists (select 1 from u where u.id = p.k) and d.x = 1")
w("p left join c on c.k = p.k join d on d.id = p.id where p.k in (select u.id from u) and d.x = 1")
w("p left join c on c.k = p.k join d on d.id = p.id where not exists (select 1 from u where u.id = p.k) and d.x = 1")
w("p left join c on c.k = p.k join d on d.id = p.id where p.k not in (select u.id from u) and d.x = 1")
w("p left join c on c.k = p.k join d on d.id = p.id where d.k not in (select u.id from u where u.id is not null) and d.x = 1")
w("p left join c on c.k = p.k join d on d.id = p.id where exists (select 1 from h where h.k = d.k and h.x = p.x) and d.id < 300")

sect("a view, a derived table, a CTE as a side")
w("vp left join c on c.k = vp.k join d on d.id = vp.id where d.x = 1", o="vp")
w("p left join vc on vc.k = p.k join d on d.id = p.id where d.x = 1", n="vc")
raw("select %L q, count(*) c, count(vc.id) cn, count(vc.one) c1, sum(vc.one) s1, count(vc.z) cz, sum(vc.k1) sk, sum(vc.cj) scj, "
    "sum(coalesce(vc.one, 100)) s2, sum(iif(vc.z is null, 1, 0)) zn from p left join vc on vc.k = p.k join d on d.id = p.id where d.x = 1;")
raw("select %L q, count(*) c, count(vc.id) cn, count(vc.one) c1, sum(vc.one) s1, count(vc.z) cz, sum(vc.k1) sk, sum(vc.cj) scj, "
    "sum(coalesce(vc.one, 100)) s2, sum(iif(vc.z is null, 1, 0)) zn from p left join vc on vc.k = p.k and vc.one = 1 join d on d.id = p.id where d.id < 400;")
raw("select %L q, count(*) c, count(vd.id) cn, count(vd.one) c1, sum(vd.one) s1, sum(vd.cj) scj, sum(coalesce(vd.one, 100)) s2 "
    "from p left join vd on vd.k = p.k join c on c.id = p.id where c.x = 1;")
raw("select %L q, count(*) c, count(vu.id) cn, count(vu.five) c5, sum(vu.five) s5, sum(coalesce(vu.five, 100)) s2 "
    "from p left join vu on vu.id = p.k join c on c.id = p.id where c.x = 1;")
raw("select %L q, count(*) c, count(vu.id) cn, count(vu.five) c5, sum(vu.five) s5, sum(coalesce(vu.five, 100)) s2 "
    "from p left join vu on vu.five = p.k join c on c.id = p.id where c.x = 1;")
raw("select %L q, count(*) c, count(n.id) cn, count(n.one) c1, sum(n.one) s1, sum(n.cj) scj, sum(coalesce(n.one, 100)) s2 "
    "from p left join (select id, k, 1 as one, coalesce(j, -1) as cj from c where x <> 0) n on n.k = p.k join d on d.id = p.id where d.x = 1;")
raw("with n as (select id, k, 1 as one, coalesce(j, -1) as cj from d where x <> 0) "
    "select %L q, count(*) c, count(n.id) cn, count(n.one) c1, sum(n.one) s1, sum(n.cj) scj, sum(coalesce(n.one, 100)) s2 "
    "from p left join n on n.k = p.k join c on c.id = p.id where c.x = 1;")
raw("select %L q, count(*) c, count(n.id) cn, count(n.one) c1, sum(n.one) s1, sum(coalesce(n.one, 100)) s2 "
    "from p left join (select id, 1 as one from u) n on n.id = p.k join d on d.id = p.id where d.x = 1;")
raw("select %L q, count(*) c, count(n.one) c1, sum(n.one) s1, sum(coalesce(n.one, 100)) s2 "
    "from p left join (select 1 as one from u where id = 4) n on 1 = 1 join d on d.id = p.id where d.x = 1;")
raw("select %L q, count(*) c, count(n.one) c1, sum(n.one) s1, sum(coalesce(n.one, 100)) s2 "
    "from p left join (select 1 as one from u where id = 5) n on 1 = 1 join d on d.id = p.id where d.x = 1;")
raw("select %L q, count(*) c, count(n.id) cn, sum(n.kk) skk, sum(coalesce(n.kk, -5)) s2 "
    "from p left join (select id, coalesce(k, 0) as kk from c) n on n.kk = p.k join d on d.id = p.id where d.x = 1;")
w("(select * from p where x <> 3) o left join c on c.k = o.k join d on d.id = o.id where d.x = 1", o="o")
w("(select id, k, j, x + 0 as x from p where x <> 3) o left join c on c.k = o.k join d on d.id = o.id where d.x = 1", o="o")
w("vp left join vc on vc.k = vp.k join d on d.id = vp.id where d.x = 1", o="vp", n="vc")
w("vp left join vc on vc.k = vp.k join vd on vd.id = vp.id where vd.x = 1", o="vp", n="vc")
w("p left join vc on vc.k = p.k and vc.cj = -1 join d on d.id = p.id where d.x = 1", n="vc")
w("p left join vc on vc.k1 = p.k join d on d.id = p.id where d.x = 1", n="vc")
w("p left join vc on vc.cj = p.j join d on d.id = p.id where d.id < 100", n="vc")
raw("select %L q, count(*) c, count(v.id) cv, count(v.did) cd, sum(v.id) sv, sum(v.did) sd from vlj v join u on u.id = v.k where u.j = 1;")
raw("select %L q, count(*) c, count(v.id) cv, count(v.did) cd, sum(v.id) sv, sum(v.did) sd, count(c.id) cc from vlj v left join c on c.k = v.dk and c.id < 100 join u on u.id = v.k where u.j = 1;")

sect("the null-supplying side is a river: LATERAL, an aggregate, a UNION, a window, a procedure")
w("p left join lateral (select first 1 c.id, c.k, c.x, c.j from c where c.k = p.k order by c.id) n on 1 = 1 join d on d.id = p.id where d.x = 1", n="n")
w("p left join lateral (select first 1 c.id, c.k, c.x, c.j from c where c.k = p.k order by c.id) n on n.x = p.x join d on d.id = p.id where d.x = 1", n="n")
w("p left join lateral (select c.id, c.k, c.x, c.j from c where c.k = p.k and c.id < 60) n on 1 = 1 join d on d.k = p.k where d.id < 60", n="n")
raw("select %L q, count(*) c, count(n.k) cn, sum(n.cnt) s1, sum(n.mid) s2, sum(coalesce(n.cnt, -1)) s3 "
    "from p left join (select k, count(*) cnt, max(id) mid from c group by k) n on n.k = p.k join d on d.id = p.id where d.x = 1;")
raw("select %L q, count(*) c, count(n.k) cn, sum(n.cnt) s1, sum(n.mid) s2, sum(coalesce(n.cnt, -1)) s3 "
    "from p left join vagg n on n.k = p.k join d on d.id = p.id where d.x = 1;")
raw("select %L q, count(*) c, count(n.cnt) cn, sum(n.cnt) s1, sum(coalesce(n.cnt, -1)) s3 "
    "from p left join (select count(*) cnt from c where id < 0) n on 1 = 1 join d on d.id = p.id where d.x = 1;")
raw("select %L q, count(*) c, count(n.cnt) cn, sum(n.cnt) s1, sum(coalesce(n.cnt, -1)) s3 "
    "from p left join (select count(*) cnt from c where id < 0) n on n.cnt = p.x join d on d.id = p.id where d.x = 1;")
raw("select %L q, count(*) c, count(n.cnt) cn, sum(n.cnt) s1, sum(coalesce(n.cnt, -1)) s3 "
    "from p left join lateral (select count(*) cnt from c where c.k = p.k) n on n.cnt > 70 join d on d.id = p.id where d.x = 1;")
w("p left join (select id, k, x, j from c where id < 100 union all select id, k, x, j from d where id > 2900) n on n.k = p.k join d on d.id = p.id where d.x = 1", n="n")
w("p left join (select id, k, x, j from c where id < 100 union select id, k, x, j from d where id > 2900) n on n.k = p.k join d on d.k = p.k where d.id < 30", n="n")
raw("select %L q, count(*) c, count(n.id) cn, sum(n.id) sn, sum(n.rn) srn, sum(coalesce(n.rn, -1)) s3 "
    "from p left join (select id, k, row_number() over (partition by k order by id) rn from c) n on n.k = p.k and n.rn <= 2 join d on d.id = p.id where d.x = 1;")
raw("select %L q, count(*) c, count(n.id) cn, sum(n.id) sn from p left join (select distinct k as id from c) n on n.id = p.k join d on d.id = p.id where d.x = 1;")
raw("select %L q, count(*) c, count(n.id) cn, sum(n.id) sn from p left join (select first 5 id, k from c order by id desc) n on n.k = p.k join d on d.id = p.id where d.x = 1;")
raw("select %L q, count(*) c, count(n.r) cn, sum(n.r) sn, sum(coalesce(n.r, -1)) s3 from p left join sp0 n on n.r = p.k join d on d.id = p.id where d.x = 1;")
raw("select %L q, count(*) c, count(n.r) cn, sum(n.r) sn, sum(coalesce(n.r, -1)) s3 from p left join sp(p.x) n on n.r = p.k join d on d.id = p.id where d.x = 1;")
raw("select %L q, count(*) c, count(c.id) cn, sum(c.id) sn, sum(s.r) sr from p left join c on c.k = p.k join sp(p.x) s on s.r > 10 where p.id < 300;")
raw("select %L q, count(*) c, count(c.id) cn, sum(c.id) sn, sum(s.r) sr from p left join c on c.k = p.k join sp(c.x) s on s.r > 10 where p.id < 300;")
raw("select %L q, count(*) c, count(c.id) cn, sum(c.id) sn, sum(s.r) sr from p left join c on c.k = p.k join sp0 s on s.r = p.k where p.id < 300;")
raw("select %L q, count(*) c, count(c.id) cn, sum(c.id) sn, sum(s.id) sr from p left join c on c.k = p.k join lateral (select first 1 d.id from d where d.k = p.k order by d.id desc) s on 1 = 1 where p.id < 300;")
raw("select %L q, count(*) c, count(c.id) cn, sum(c.id) sn, sum(s.id) sr from p left join c on c.k = p.k and c.id < 500 join lateral (select first 1 d.id from d where d.k is not distinct from c.k order by d.id desc) s on 1 = 1 where p.id < 300;")
raw("select %L q, count(*) c, count(c.id) cn, sum(c.id) sn, sum(s.cnt) sr from p left join c on c.k = p.k join (select k, count(*) cnt from d group by k) s on s.k = p.k where p.id < 300;")

sect("several outer joins")
w("p left join c on c.k = p.k left join u on u.id = p.j join d on d.id = p.id where d.x = 1")
raw("select %L q, count(*) c, count(c.id) cc, count(u.id) cu, sum(c.id) sc, sum(u.id) su from p left join c on c.k = p.k left join u on u.id = c.j join d on d.id = p.id where d.x = 1;")
raw("select %L q, count(*) c, count(u.id) cu, count(c.id) cc, sum(u.id) su, sum(c.id) sc from (p left join u on u.id = p.k) join (d left join c on c.k = d.k and c.id < 50) on d.id = p.id;")
raw("select %L q, count(*) c, count(u.id) cu, count(c.id) cc, sum(u.id) su, sum(c.id) sc from (p left join u on u.id = p.k) join (d left join c on c.k = d.k and c.id < 50) on d.id = p.id where d.x = 1 and p.x = 2;")
raw("select %L q, count(*) c, count(u.id) cu, count(c.id) cc, sum(u.id) su, sum(c.id) sc from (p left join u on u.id = p.k) join (d left join c on c.k = d.k and c.id < 50) on d.k = p.k where d.id < 100 and p.id < 100;")
raw("select %L q, count(*) c, count(u.id) cu, count(c.id) cc, sum(u.id) su, sum(c.id) sc from (p left join u on u.id = p.k) join d on d.id = p.id left join c on c.j = u.j and c.id < 30 where d.x = 1;")
raw("select %L q, count(*) c, count(u.id) cu, count(c.id) cc, sum(u.id) su, sum(c.id) sc from (p left join u on u.id = p.k) join (d left join c on c.id = d.id and c.x = 1) on d.id = p.id join t3 on t3.id = p.id where t3.a = 2;")
raw("select %L q, count(*) c, count(u.id) cu, count(c.id) cc, sum(u.id) su, sum(c.id) sc from p left join u on u.id = p.k join d on d.id = p.id left join c on c.id = d.id and c.x = 1 join t3 on t3.id = p.id where t3.a = 2;")
raw("select %L q, count(*) c, count(u.id) cu, count(c.id) cc, sum(u.id) su, sum(c.id) sc from p left join (u left join c on c.j = u.j and c.id < 20) on u.id = p.k join d on d.id = p.id where d.x = 1;")
raw("select %L q, count(*) c, count(u.id) cu, count(c.id) cc, sum(u.id) su, sum(c.id) sc from p left join (u join c on c.j = u.j and c.id < 20) on u.id = p.k join d on d.id = p.id where d.x = 1;")
raw("select %L q, count(*) c, count(u.id) cu, count(c.id) cc, sum(u.id) su, sum(c.id) sc from p full join u on u.id = p.k join d on d.id = p.id left join c on c.id = d.id and c.x = 1 where d.x = 1;")
raw("select %L q, count(*) c, count(p.id) cp, count(u.id) cu, count(c.id) cc, sum(u.id) su, sum(c.id) sc from u left join p on p.k = u.id and p.id < 100 join c on c.j = u.j where c.id < 40;")
raw("select %L q, count(*) c, count(p2.id) c2, sum(p2.id) s2, sum(p3.id) s3 from p left join p p2 on p2.id = p.k join p p3 on p3.id = p.id + 1 where p3.x = 1;")
raw("select %L q, count(*) c, count(p2.id) c2, sum(p2.id) s2, sum(p3.id) s3 from p left join p p2 on p2.k = p.k and p2.id < 40 join p p3 on p3.id = p.id + 1 where p3.x = 1;")

sect("a chain of cross joins, a condition over a third stream")
raw("select %L q, count(*) c, count(u.id) cu, sum(u.id) su, sum(d.id) sd, sum(p.id) sp from d cross join p left join u on u.id = d.k where d.id < 20 and p.id < 20;")
raw("select %L q, count(*) c, count(u.id) cu, sum(u.id) su, sum(d.id) sd, sum(p.id) sp from d cross join p left join u on u.id = d.k and u.j = p.j where d.id < 20 and p.id < 20;")
raw("select %L q, count(*) c, count(u.id) cu, sum(u.id) su, sum(d.id) sd, sum(p.id) sp from d cross join p left join u on u.id = p.k where d.id < 20 and p.id < 20;")
raw("select %L q, count(*) c, count(u.id) cu, sum(u.id) su, sum(d.id) sd, sum(p.id) sp from d join p on p.id = d.id left join u on u.id = d.k + p.x where d.x = 1;")
raw("select %L q, count(*) c, count(u.id) cu, sum(u.id) su, sum(e.id) se, sum(p.id) sp from p left join u on u.id = p.k cross join e;")
raw("select %L q, count(*) c, count(u.id) cu, sum(u.id) su, sum(t.id) st, sum(p.id) sp from p left join u on u.id = p.k cross join (select id from u where id < 4) t where p.id < 100;")
raw("select %L q, count(*) c, count(c.id) cc, sum(c.id) sc, sum(p.id) sp from p left join c on c.k = p.k where p.id < 200;")
raw("select %L q, count(*) c, count(c.id) cc, sum(c.id) sc, sum(p.id) sp from p left join c on c.k = p.k join rdb$database on 1 = 1 where p.id < 200;")

sect("more tables")
raw("select %L q, count(*) c, count(c.id) cc, sum(c.id) sc, sum(p.id) sp, sum(t3.id) st, sum(u.id) su from p left join c on c.k = p.k join d on d.id = p.id join t3 on t3.id = d.id join u on u.id = t3.b where d.x = 1;")
raw("select %L q, count(*) c, count(c.id) cc, sum(c.id) sc, sum(p.id) sp, sum(t3.id) st, sum(u.id) su from t3 join u on u.id = t3.b join d on d.id = t3.id join (p left join c on c.k = p.k) on p.id = d.id where d.x = 1;")
raw("select %L q, count(*) c, count(c.id) cc, sum(c.id) sc, sum(p.id) sp, sum(t3.id) st, sum(u.id) su, sum(h.x) sh from p left join c on c.k = p.k and c.id < 300 join d on d.id = p.id join t3 on t3.id = d.id join u on u.id = t3.b join h on h.k = u.id where d.x = 1 and h.j = 2;")
raw("select %L q, count(*) c, count(c.id) cc, sum(c.id) sc, sum(p.id) sp, sum(t3.id) st from p left join c on c.k = p.k join t3 on t3.id = p.id join d on d.id = t3.id + 1000 join e on 1 = 1;")
raw("select %L q, count(*) c, count(c.id) cc, sum(c.id) sc, sum(p.id) sp, sum(t3.id) st from p left join c on c.id = p.id + 1 join t3 on t3.id = p.id join d on d.id = t3.id + 1000 join g on g.k = d.k where g.j = 3 and t3.a = 1;")

sect("the join in a sub-query, a derived table, a UNION")
raw("select %L q, count(*) c, sum(t.id) s1, sum(t.cid) s2, count(t.cid) c2 from u join (select p.id, p.k, c.id cid from p left join c on c.k = p.k join d on d.id = p.id where d.x = 1) t on t.k = u.id;")
raw("select %L q, count(*) c, sum(o.id) s1 from d o where exists (select 1 from p left join c on c.k = p.k join u on u.id = p.j where p.id = o.id and c.id is null);")
raw("select %L q, count(*) c, sum(o.id) s1 from d o where o.id in (select p.id from p left join c on c.k = p.k and c.x = o.x join u on u.id = p.j);")
raw("select %L q, count(*) c, sum(o.id) s1, sum((select count(c.id) from p left join c on c.k = p.k join u on u.id = p.j where p.id = o.id)) s2 from d o where o.id < 300;")
raw("select %L q, count(*) c, sum(o.id) s1, sum((select count(*) from p left join c on c.k = p.k and c.j = o.j join u on u.id = p.j where p.id = o.id)) s2 from d o where o.id < 300;")
raw("select %L q, count(*) c, sum(o.id) s1 from d o where not exists (select 1 from p left join u on u.id = p.k join c on c.id = p.id where p.id = o.id and u.id is not null);")
raw("select %L q, count(*) c, sum(t.a) s1, sum(t.b) s2 from (select p.id a, c.id b from p left join c on c.k = p.k join d on d.id = p.id where d.x = 1 "
    "union all select p.id, u.id from p left join u on u.id = p.k join d on d.id = p.id where d.x = 2) t;")
raw("with recursive r as (select p.id, p.k, c.id cid, 1 lvl from p left join c on c.id = p.k join u on u.id = p.j where p.id < 20 "
    "union all select p.id, p.k, c.id, r.lvl + 1 from r join p on p.id = r.id + 20 left join c on c.id = p.k join u on u.id = p.j where r.lvl < 4) "
    "select %L q, count(*) c, sum(id) s1, sum(cid) s2, count(cid) c2, sum(lvl) s3 from r;")

sect("ORDER BY, FIRST, DISTINCT, GROUP BY above the join")
raw("select %L q, count(*) c, sum(a) s1, sum(b) s2, count(b) c2 from (select first 20 p.id a, c.id b from p left join c on c.k = p.k join d on d.id = p.id where d.x = 1 order by p.id, c.id) t;")
raw("select %L q, count(*) c, sum(a) s1, sum(b) s2, count(b) c2 from (select first 20 skip 5 p.id a, c.id b from p left join c on c.k = p.k join d on d.id = p.id where d.x = 1 order by p.id desc, c.id desc) t;")
raw("select %L q, count(*) c, sum(a) s1, sum(b) s2, count(b) c2 from (select first 30 p.id a, u.id b from p left join u on u.id = p.k join d on d.id = p.id where d.x = 1 order by p.id) t;")
raw("select %L q, count(*) c, sum(a) s1, sum(b) s2, count(b) c2 from (select first 30 p.id a, u.id b from p left join u on u.id = p.k join c on c.id = p.id where c.j = 1 order by c.j, p.id desc) t;")
raw("select %L q, count(*) c, sum(a) s1, sum(b) s2, count(b) c2 from (select distinct p.k a, c.j b from p left join c on c.k = p.k join d on d.id = p.id where d.x = 1) t;")
raw("select %L q, count(*) c, sum(a) s1, sum(b) s2, sum(n) s3 from (select p.k a, c.j b, count(*) n from p left join c on c.k = p.k join d on d.id = p.id where d.x = 1 group by p.k, c.j) t;")
raw("select %L q, count(*) c, sum(a) s1, sum(n) s3, sum(m) s4 from (select p.x a, count(c.id) n, max(c.id) m from p left join c on c.k = p.k join d on d.id = p.id where d.x = 1 group by p.x) t;")
raw("select %L q, count(*) c, count(c.id) cn, min(c.id) mn, max(c.id) mx, min(p.id) pn, max(p.id) px, avg(c.k) ak from p left join c on c.k = p.k join d on d.id = p.id where d.x = 1;")
raw("select %L q, count(distinct c.id) cd, count(distinct p.id) pd, count(distinct c.j) jd from p left join c on c.k = p.k join d on d.id = p.id where d.x = 1;")
raw("select %L q, list(a || ':' || coalesce(b, -1), ',') l from (select first 12 p.id a, u.id b from p left join u on u.id = p.k join d on d.id = p.id where d.x = 1 order by p.id) t;")
raw("select %L q, count(*) c from p left join u on u.id = p.k join d on d.id = p.id;")
raw("select %L q, count(*) c from p left join c on c.k = p.k join d on d.id = p.id where d.x = 1;")
raw("select %L q, count(*) c from p left join u on u.id = p.k join d on d.k = p.k;")
raw("select %L q, count(*) c, count(u.id) cu from p left join u on u.id = p.k join d on d.k = p.k;")

open(sys.argv[1], "w", encoding="utf-8", newline="\n").write("\n".join(out) + "\n")
print("queries:", num[0])
