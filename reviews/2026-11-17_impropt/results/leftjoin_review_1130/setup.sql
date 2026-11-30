set bail off;
create database 'cf1' user SYSDBA default character set utf8;
create table p (id int not null primary key, k int, j int, x int, n numeric(10,2), s varchar(10), ci varchar(10) collate unicode_ci);
create table c (id int not null primary key, k int, j int, x int, n numeric(10,2), s varchar(10), ci varchar(10) collate unicode_ci);
create table d (id int not null primary key, k int, j int, x int, n numeric(10,2), s varchar(10), ci varchar(10) collate unicode_ci);
create table e (id int not null primary key, k int, j int, x int);
create table u (id int not null primary key, j int);
create table h (k int not null, j int, x int);
create table g (k int, j int);
commit;
set term ^;
execute block as
  declare i int = 1;
  declare h int;
begin
  while (i <= 2000) do
  begin
    h = mod(i * 7919 + 13, 100003);
    insert into p (id, k, j, x, n, s, ci) values (:i,
      iif(mod(:i, 10) = 0, null, mod(:h, 60)),
      iif(mod(:i, 7) = 0, null, mod(:h, 5)),
      mod(:i, 4),
      iif(mod(:i, 13) = 0, null, mod(:h, 60) + iif(mod(:h, 6) = 0, 0.50, 0)),
      iif(mod(:i, 11) = 0, null, iif(mod(:h, 3) = 0, 'a', iif(mod(:h, 3) = 1, 'A', 'b '))),
      iif(mod(:i, 17) = 0, null, iif(mod(:h, 3) = 0, 'a', iif(mod(:h, 3) = 1, 'A', 'c'))));
    i = i + 1;
  end
  i = 1;
  while (i <= 3000) do
  begin
    h = mod(i * 104729 + 7, 100019);
    insert into c (id, k, j, x, n, s, ci) values (:i,
      iif(mod(:i, 9) = 0, null, mod(:h, 40) * 2),
      iif(mod(:i, 5) = 0, null, mod(:h, 5)),
      mod(:i, 3),
      iif(mod(:i, 8) = 0, null, mod(:h, 40) * 2),
      iif(mod(:i, 6) = 0, null, iif(mod(:h, 3) = 0, 'a', iif(mod(:h, 3) = 1, 'b', 'B '))),
      iif(mod(:i, 6) = 0, null, iif(mod(:h, 3) = 0, 'a', iif(mod(:h, 3) = 1, 'b', 'B'))));
    i = i + 1;
  end
  i = 0;
  while (i <= 58) do
  begin
    insert into u (id, j) values (:i, iif(mod(:i, 4) = 0, null, mod(:i, 5)));
    i = i + 2;
  end
end^
set term ;^
commit;
insert into d select * from c;
commit;
insert into h select k, j, x from d where k is not null;
insert into g select k, j from d where k is not null and id < 1500;
commit;
create index c_k on c (k);
create index c_j on c (j);
create view vne as select p.id, p.k, p.j, p.x from p where not exists (select 1 from d where d.k = p.k);
create view vlj as select p.id, p.k, p.j, p.x, d.id as did, d.k as dk, d.j as dj from p left join d on d.k = p.k;
commit;
set statistics index c_k;
set statistics index c_j;
commit;
-- ===== the additions for the LEFT JOIN review =====
create view vp as select id, k, j, x, s, ci from p where x <> 3;
create view vc as select id, k, j, x, 1 as one, k + 1 as k1, coalesce(j, -1) as cj, 'z' as z from c where x <> 0;
create view vd as select id, k, j, x, 1 as one, coalesce(j, -1) as cj from d;
create view vu as select id, j, 5 as five from u where id > 10;
create view vagg as select k, count(*) as cnt, max(id) as mid from c group by k;
create index u_j on u (j);
create table t3 (id int not null primary key, a int, b int, v varchar(10));
insert into t3 select id, mod(id, 7), iif(mod(id, 5) = 0, null, mod(id, 11)), iif(mod(id, 3) = 0, 'a', 'A') from p where id <= 300;
commit;
set term ^;
create procedure sp (a int) returns (r int) as
begin
  r = a; suspend;
  r = a + 10; suspend;
end^
create procedure sp0 returns (r int) as
begin
  r = 2; suspend;
  r = 4; suspend;
  r = null; suspend;
end^
set term ;^
commit;
set statistics index u_j;
commit;
