-- Test 98: a sub-query with a LEFT JOIN must give the same value in every copy of it.
-- The optimizer note 4.76: a left join is lifted into the join order of its RSE, the condition of the join
-- is kept apart from the relations of the RSE.
-- The optimizer clones a sub-query after its compile in two places: "X BETWEEN A AND B" is split into
-- "X >= A" and "X <= B", and the reversed half of a FULL JOIN gets a copy of the condition.
-- The defect (hqbird 80410e4b1a): the copy of the RSE took the lifted relations without the condition of the
-- join. In the copy the null-supplying table was an inner stream with no condition: a cross join.
-- The alias "tstsqc" must have SubQueryConversion = true in databases.conf (the defect does not depend on it).
-- Expected: G01 1; G02 ok; G03 one row (1, 1); G04 ok; G05 1; G06 1; G07 one row (1, 1); G08 1; G09 2 0;
--           G10 1; G11 1.
-- The build with the defect: G02 and G04 no row; G03 and G07 a second row (1, NULL); G05 0.
set bail off;
set names utf8;
create database 'tstsqc' user SYSDBA default character set utf8;
create table a (id int, k int);
create table b (k int);
create table c (id int);
create table x (id int);
create table y (id int);
commit;
insert into a values (1, 10);
insert into b values (10);
insert into b values (20);
insert into b values (30);
insert into c values (1);
insert into x values (1);
insert into y values (1);
commit;
set list on;
select 'G01' q, count(*) n from a left join b on b.k = a.k join c on c.id = a.id;
select 'G02' q, 'ok' r from rdb$database
  where (select count(*) from a left join b on b.k = a.k join c on c.id = a.id) between 1 and 1;
select 'G03' q, x.id xid, y.id yid from x full join y on x.id = y.id
  and (select count(*) from a left join b on b.k = a.k join c on c.id = a.id where a.id = x.id) = 1;
select 'G04' q, 'ok' r from rdb$database
  where (select count(*) from a left join b on b.k = a.k) between 1 and 1;
select 'G05' q, count(*) n from a o
  where (select count(b.k) from a left join b on b.k = a.k + 1 join c on c.id = a.id where a.id = o.id) between 0 and 0;
select 'G06' q, count(*) n from a o
  where exists (select 1 from a left join b on b.k = a.k + 1 join c on c.id = a.id where a.id = o.id and a.k between 5 and 15);
select 'G07' q, x.id xid, y.id yid from x full join y on x.id = y.id
  and exists (select 1 from a left join b on b.k = a.k + 1 join c on c.id = a.id where a.id = x.id group by a.id having count(*) = 1);
select 'G08' q, count(*) n from x full join
  (select a.id, b.k from a left join b on b.k = a.k + 1 join c on c.id = a.id) t on t.id = x.id;
select 'G09' q, count(*) n, count(t.k) m from x full join
  (select a.id, b.k from a left join b on b.k = a.k + 1 join c on c.id = a.id) t on t.id = x.id + 5;
select 'G10' q, count(*) n from rdb$database
  where (select count(*) from a left join b on b.k = a.k + 1 join c on c.id = a.id) in (1, 5);
select 'G11' q, count(*) n from rdb$database
  where 1 between (select count(*) from a left join b on b.k = a.k + 1 join c on c.id = a.id) and 2;
commit;
drop database;
