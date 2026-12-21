set bail off;
set names utf8;
recreate table t (k integer, v integer);
recreate table orders (id integer not null primary key, status char(1));
recreate table lines (order_id integer, qty integer);
commit;
set term ^;
execute block as declare i integer = 0; begin
  while (i < 100000) do begin
    insert into t values (mod(:i, 1000), :i);
    insert into orders values (:i, iif(mod(:i, 100) = 0, 'X', 'N'));
    insert into lines values (:i, 1); insert into lines values (:i, 2); insert into lines values (:i, 3); insert into lines values (:i, 4);
    i = i + 1;
  end
end^
set term ;^
commit;
create index lines_order on lines (order_id);
create index t_k on t (k);
commit;
alter database add extended statistics;
commit;
alter database refresh statistics full;
commit;
set list on;
select 'F1' q, count(*) n from (select k, count(*) c from t where k in (1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38,39,40,41,42,43,44,45,46,47,48,49,50) group by k having count(v) > 50);
select 'F2' q, count(*) n from orders o join (select order_id, count(qty) c from lines group by order_id) d on d.order_id = o.id where o.status = 'X' and d.c > 2;
set list off;
set planonly on;
set explain on;
-- F1
select k, count(*) c from t where k in (1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38,39,40,41,42,43,44,45,46,47,48,49,50) group by k having count(v) > 50;
-- F2
select o.id, d.c from orders o join (select order_id, count(qty) c from lines group by order_id) d on d.order_id = o.id where o.status = 'X' and d.c > 2;
