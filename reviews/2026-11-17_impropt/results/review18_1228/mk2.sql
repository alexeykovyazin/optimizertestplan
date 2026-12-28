create table a (id int not null primary key, k int, g int, x int, c1 int, c2 int, c3 int, c4 int);
create table b (id int not null primary key, k int, m int, v int, s varchar(20), dt date, ts timestamp, n numeric(9,2));
create table c (id int not null primary key, k int, m int, v int, s varchar(20), dt date, ts timestamp, n numeric(15,4));
create index b_v on b (v);
create index c_v on c (v);
commit;
set term ^;
execute block as declare i int = 1; begin
 while (i <= 20000) do begin
  insert into a values (:i, :i, mod(:i, 50), mod(:i, 7), mod(:i,20), mod(:i,20), mod(:i,20), mod(:i,20));
  insert into b values (:i, :i, mod(:i, 10), mod(:i, 1000), 'S' || mod(:i, 100), date '2020-01-01' + mod(:i, 1000), timestamp '2020-01-01 10:00:00' + mod(:i, 1000), mod(:i, 100) / 4.0);
  insert into c values (:i, :i, mod(:i, 10), mod(:i, 1000), iif(mod(:i, 7) = 0, null, 's' || mod(:i, 100)), date '2020-01-01' + mod(:i, 500), timestamp '2020-01-01 10:00:00' + mod(:i, 500), mod(:i, 100) / 8.0);
  i = i + 1; end
end^
set term ;^
commit;
create view v_un (k, m, v, s, dt, ts, n) as select k, m, v, s, dt, ts, n from b union all select k, m, v, s, dt, ts, n from c;
create view v_ag (k, m, v, s, dt, ts, n) as select k, max(m), v, s, dt, ts, sum(n) from b group by k, v, s, dt, ts;
create view v_mix (k, z) as select k, s from b union all select k, v from c;
commit;
set statistics index b_v; set statistics index c_v; commit;
