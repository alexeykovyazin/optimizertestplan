create table a (id int not null primary key, k int, g int, x int);
create table b (id int not null primary key, k int, m int, v int);
create table c (id int not null primary key, k int, m int, v int);
create table d (id int not null primary key, k int, s int, cb computed by (coalesce(s, 5)));
commit;
set term ^;
execute block as declare i int = 1; begin
 while (i <= 1500) do begin
  insert into a values (:i, :i, mod(:i, 50), mod(:i, 7));
  insert into d (id, k, s) values (:i, iif(mod(:i, 3) = 0, null, :i), iif(mod(:i, 4) = 0, null, mod(:i, 9)));
  if (mod(i, 2) = 0) then insert into b values (:i, :i, iif(mod(:i, 10) = 0, null, mod(:i, 5)), iif(mod(:i, 6) = 0, null, mod(:i, 11)));
  if (mod(i, 5) = 1) then insert into c values (:i, :i, iif(mod(:i, 15) = 1, null, mod(:i, 5)), iif(mod(:i, 25) = 1, null, mod(:i, 11)));
  i = i + 1; end
end^
set term ;^
commit;
create view v_un (k, m, v) as select k, m, v from b union all select k, m, v from c;
create view v_ag (k, m, n, s) as select k, m, count(*), sum(v) from b group by k, m;
create view v_win (k, m, v, rn) as select k, m, v, row_number() over (partition by k order by id) from b;
create view v_cb (k, cb) as select k, cb from d;
create view v_cbw (k, cb, rn) as select k, cb, row_number() over (partition by k order by id) from d;
create view v_cbd (k, cb) as select distinct k, cb from d;
create view v_cbj (k, cb, v) as select d.k, d.cb, b.v from d join b on b.k = d.k;
create view v_ctj (k, s, v) as select d.k, d.s, b.v from d join b on b.k = d.k;
create view v_ctl (k, s, v) as select d.k, d.s, b.v from d left join b on b.k = d.k;
create view v_co (k, z) as select k, coalesce(v, 0) from b;
create view v_co2 (k, z) as select k, z from v_co;
create view v_co3 (k, z, y) as select c1.k, c1.z, b.v from v_co c1 join b on b.k = c1.k;
create view v_unco (k, z) as select k, coalesce(v, 0) from b union all select k, 7 from c;
create view v_agco (k, n) as select k, coalesce(sum(v), 0) from b group by k;
commit;
