set bail off;
set list on;
-- ===== PSQL objects with a LEFT JOIN followed by an inner join (compiled from BLR) =====
create view vlj2 as select p.id, p.k, p.x, c.id as cid, c.j as cj, d.x as dx
  from p left join c on c.k = p.k join d on d.id = p.id;
create view vlj3 (id, k, uid, one) as select p.id, p.k, n.id, n.one
  from p left join (select id, 1 as one from u) n on n.id = p.k join d on d.id = p.id where d.x = 1;
set term ^;
create procedure plj (v int, w int) returns (cnt int, cn int, sn bigint) as
begin
  select count(*), count(c.id), sum(c.id) from p left join c on c.k = p.k and c.x = :v join d on d.id = p.id
    where d.x = :w into :cnt, :cn, :sn;
  suspend;
end^
create procedure plj2 (w int) returns (id int, cid int) as
begin
  for select p.id, c.id from p left join c on c.k = p.k and c.id < 100 join d on d.id = p.id where p.k = :w
    into :id, :cid do suspend;
end^
create function flj (pid int) returns int as
begin
  return (select count(c.id) from p left join c on c.k = p.k join u on u.id = p.j where p.id = :pid);
end^
create table lg2 (id int not null primary key, c int, cn int)^
create trigger lg2_bi for lg2 before insert as
begin
  select count(*), count(u.id) from p left join u on u.id = p.k join d on d.id = p.id where d.x = new.id
    into new.c, new.cn;
end^
set term ;^
commit;
select 'PS01' q, count(*) c, count(cid) cn, sum(cid) sn, sum(cj) sj, sum(dx) sx from vlj2 where dx = 1;
select 'PS02' q, count(*) c, count(cid) cn, sum(cid) sn, sum(cj) sj, sum(dx) sx from vlj2 where k = 4;
select 'PS03' q, count(*) c, count(cid) cn, sum(cid) sn, sum(cj) sj, sum(dx) sx from vlj2 where k is null;
select 'PS04' q, count(*) c, count(v.cid) cn, sum(v.cid) sn, sum(u.j) sj from vlj2 v join u on u.id = v.k where v.dx = 2;
select 'PS05' q, count(*) c, count(uid) cn, count(one) c1, sum(one) s1, sum(coalesce(one, 100)) s2 from vlj3;
select 'PS06' q, count(*) c, count(v.uid) cn, count(v.one) c1, sum(coalesce(v.one, 100)) s2, count(c.id) cc from vlj3 v left join c on c.id = v.uid join t3 on t3.id = v.id;
select 'PS07' q, cnt, cn, sn from plj(1, 1);
select 'PS08' q, cnt, cn, sn from plj(2, 0);
select 'PS09' q, cnt, cn, sn from plj(null, 1);
select 'PS10' q, count(*) c, count(cid) cn, sum(id) s1, sum(cid) s2 from plj2(4);
select 'PS11' q, count(*) c, count(cid) cn, sum(id) s1, sum(cid) s2 from plj2(5);
select 'PS12' q, count(*) c, count(cid) cn, sum(id) s1, sum(cid) s2 from plj2(null);
select 'PS13' q, count(*) c, count(t.cid) cn, sum(t.id) s1, sum(t.cid) s2 from u join plj2(u.id) t on 1 = 1 where u.id < 12;
select 'PS14' q, sum(flj(d.id)) s from d where d.id < 200;
insert into lg2 (id) values (1);
insert into lg2 (id) values (2);
select 'PS15' q, id, c, cn from lg2 order by id;
commit;
-- ===== parameters =====
set term ^;
execute block returns (q varchar(4), c int, cn int, sn bigint) as
  declare v int;
  declare w int;
begin
  q = 'PA01'; v = 1; w = 4;
  select count(*), count(c.id), sum(c.id) from p left join c on c.k = p.k and c.x = :v join d on d.id = p.id where p.k = :w into :c, :cn, :sn;
  suspend;
  q = 'PA02'; v = 2; w = null;
  select count(*), count(c.id), sum(c.id) from p left join c on c.k = p.k and c.x = :v join d on d.id = p.id where p.k = :w into :c, :cn, :sn;
  suspend;
  q = 'PA03'; v = 1; w = 6;
  select count(*), count(c.id), sum(c.id) from p left join c on c.k = :w and :v = 1 join d on d.id = p.id where d.x = 1 and p.id < 50 into :c, :cn, :sn;
  suspend;
  q = 'PA04'; v = 0;
  select count(*), count(c.id), sum(c.id) from p left join c on c.k = :w and :v = 1 join d on d.id = p.id where d.x = 1 and p.id < 50 into :c, :cn, :sn;
  suspend;
  q = 'PA05'; v = 3;
  select count(*), count(u.id), sum(u.id) from p left join u on u.id = p.k + :v join d on d.id = p.id where d.x = 1 into :c, :cn, :sn;
  suspend;
  q = 'PA06'; w = 4;
  select count(*), count(c.id), sum(c.id) from p left join c on c.k = p.k join d on d.id = p.id where p.k in (:w, :v, 8) into :c, :cn, :sn;
  suspend;
  q = 'PA07'; w = null;
  select count(*), count(c.id), sum(c.id) from p left join c on c.k = p.k join d on d.id = p.id where p.k is not distinct from :w into :c, :cn, :sn;
  suspend;
end^
set term ;^
-- ===== DML: the changes are rolled back; the sums of the tables are printed after every statement =====
select 'DM00' q, count(*) c, sum(id) s1, sum(k) s2, sum(j) s3, sum(x) s4, sum(n) s5, sum(char_length(s)) s6 from p;
update p set x = x + 1 where p.id in (select p2.id from p p2 left join c on c.k = p2.k join d on d.id = p2.id where d.x = 1 and c.id is null);
select 'DM01' q, count(*) c, sum(id) s1, sum(k) s2, sum(j) s3, sum(x) s4, sum(n) s5, sum(char_length(s)) s6 from p;
rollback;
update p set x = (select count(c.id) from p p2 left join c on c.k = p2.k and c.id < 50 join u on u.id = p2.j where p2.id = p.id) where p.id < 400;
select 'DM02' q, count(*) c, sum(id) s1, sum(k) s2, sum(j) s3, sum(x) s4, sum(n) s5, sum(char_length(s)) s6 from p;
rollback;
delete from p where exists (select 1 from p p2 left join u on u.id = p2.k join d on d.id = p2.id where p2.id = p.id and d.x = 1 and u.id is null);
select 'DM03' q, count(*) c, sum(id) s1, sum(k) s2, sum(j) s3, sum(x) s4, sum(n) s5, sum(char_length(s)) s6 from p;
rollback;
merge into t3 using (select p.id, count(c.id) n from p left join c on c.k = p.k join d on d.id = p.id where d.x = 1 group by p.id) s
  on t3.id = s.id when matched then update set t3.b = s.n when not matched then insert (id, a, b) values (s.id + 100000, 1, s.n);
select 'DM04' q, count(*) c, sum(id) s1, sum(a) s2, sum(b) s3 from t3;
rollback;
insert into e (id, k, j, x) select p.id, c.id, p.j, p.x from p left join c on c.id = p.k join d on d.id = p.id where d.x = 1;
select 'DM05' q, count(*) c, sum(id) s1, sum(k) s2, sum(j) s3, sum(x) s4, count(k) ck from e;
rollback;
update p set s = 'q' where p.id in (select first 30 p2.id from p p2 left join c on c.k = p2.k join d on d.id = p2.id where d.x = 1 order by p2.id);
select 'DM06' q, count(*) c, sum(id) s1, sum(k) s2, sum(j) s3, sum(x) s4, sum(n) s5, sum(char_length(s)) s6 from p;
rollback;
-- ===== a cursor over the join: a positioned update of the preserved side and of the joined table =====
set term ^;
execute block returns (q varchar(4), n int) as
  declare a int;
  declare b int;
begin
  q = 'CU01'; n = 0;
  for select p.id, u.id as uid from p left join u on u.id = p.k join d on d.id = p.id where d.x = 1 and p.id < 300 into :a, :b as cursor cu do
  begin
    update p set x = x + 10 where current of cu;
    n = n + 1;
  end
  suspend;
end^
set term ;^
select 'CU02' q, count(*) c, sum(id) s1, sum(k) s2, sum(j) s3, sum(x) s4, sum(n) s5, sum(char_length(s)) s6 from p;
rollback;
set term ^;
execute block returns (q varchar(4), n int) as
  declare a int;
  declare b int;
begin
  q = 'CU03'; n = 0;
  for select p.id, u.id as uid from p left join u on u.id = p.k join d on d.id = p.id where d.x = 1 and p.id < 300 into :a, :b as cursor cu do
  begin
    update d set x = x + 10 where current of cu;
    n = n + 1;
  end
  suspend;
end^
set term ;^
select 'CU04' q, count(*) c, sum(id) s1, sum(k) s2, sum(j) s3, sum(x) s4, sum(n) s5, sum(char_length(s)) s6 from d;
rollback;
set term ^;
execute block returns (q varchar(4), n int) as
  declare a int;
  declare b int;
begin
  q = 'CU05'; n = 0;
  for select p.id, u.id as uid from p left join u on u.id = p.k join d on d.id = p.id where d.x = 1 and p.id < 300 into :a, :b as cursor cu do
  begin
    update u set j = j + 10 where current of cu;
    n = n + 1;
  end
  suspend;
end^
set term ;^
select 'CU06' q, count(*) c, sum(id) s1, sum(j) s2 from u;
rollback;
-- ===== WITH LOCK: an error is expected on every build; the table must stay intact =====
select 'WL01' q, count(*) c from (select p.id from p left join u on u.id = p.k join d on d.id = p.id where d.x = 1 with lock);
select p.id from p left join u on u.id = p.k join d on d.id = p.id where d.x = 1 and p.id < 5 with lock;
rollback;
select 'WL02' q, count(*) c, sum(id) s1, sum(k) s2, sum(j) s3, sum(x) s4, sum(n) s5, sum(char_length(s)) s6 from p;
select 'WL03' q, count(*) c, sum(id) s1, sum(k) s2, sum(j) s3, sum(x) s4, sum(n) s5, sum(char_length(s)) s6 from d;
select 'WL04' q, count(*) c, sum(id) s1, sum(j) s2 from u;
-- ===== an explicit plan =====
select 'PL01' q, count(*) c, count(c.id) cn, sum(c.id) sn from p left join c on c.k = p.k join d on d.id = p.id where d.x = 1
  plan join (hash (p natural, c natural), d index (rdb$primary3));
select 'PL02' q, count(*) c, count(c.id) cn, sum(c.id) sn from p left join c on c.k = p.k join d on d.id = p.id where d.x = 1
  plan join (join (p natural, c index (c_k)), d index (rdb$primary3));
-- ===== the recursive CTE =====
with recursive r as (select p.id, p.k, c.id cid, 1 lvl from p left join c on c.id = p.k join u on u.id = p.j where p.id < 20
  union all select q.id, q.k, q.cid, r.lvl + 1 from r join (select p.id, p.k, c.id cid from p left join c on c.id = p.k join u on u.id = p.j) q on q.id = r.id + 20 where r.lvl < 4)
select 'RC01' q, count(*) c, sum(id) s1, sum(cid) s2, count(cid) c2, sum(lvl) s3 from r;
drop trigger lg2_bi;
drop table lg2;
drop function flj;
drop procedure plj2;
drop procedure plj;
drop view vlj3;
drop view vlj2;
commit;
