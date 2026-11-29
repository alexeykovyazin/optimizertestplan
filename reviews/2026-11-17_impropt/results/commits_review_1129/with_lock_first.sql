set bail off;
set list on;
create view vex as select id, k, j, x from p where exists (select 1 from d where d.k = p.k);
create view vnx as select id, k, j, x from p where not exists (select 1 from d where d.k = p.k);
commit;
select 'WM00' q, count(*) c, sum(id) s, sum(k) sk, sum(j) sj, sum(x) sx, sum(n) sn, sum(char_length(s)) ss, sum(char_length(ci)) sc from p;
set term ^;
execute block returns (q varchar(5), c int) as declare i int; begin
  q = 'WM01'; c = 0;
  for select first 300 p.id from p where exists (select 1 from d where d.k = p.k) with lock into :i do c = c + 1;
  suspend;
end^
set term ;^
select 'WM02' q, count(*) c, sum(id) s, sum(k) sk, sum(j) sj, sum(x) sx, sum(n) sn, sum(char_length(s)) ss, sum(char_length(ci)) sc from p;
rollback;
select 'WM03' q, count(*) c, sum(id) s, sum(k) sk, sum(j) sj, sum(x) sx, sum(n) sn, sum(char_length(s)) ss, sum(char_length(ci)) sc from p;
set term ^;
execute block returns (q varchar(5), c int) as declare i int; begin
  q = 'WM04'; c = 0;
  for select first 300 skip 5 p.id from p where not exists (select 1 from d where d.k = p.k) with lock into :i do c = c + 1;
  suspend;
end^
set term ;^
select 'WM05' q, count(*) c, sum(id) s, sum(k) sk, sum(j) sj, sum(x) sx, sum(n) sn, sum(char_length(s)) ss, sum(char_length(ci)) sc from p;
rollback;
select 'WM06' q, count(*) c, sum(id) s, sum(k) sk, sum(j) sj, sum(x) sx, sum(n) sn, sum(char_length(s)) ss, sum(char_length(ci)) sc from p;
set term ^;
execute block returns (q varchar(5), c int) as declare i int; begin
  q = 'WM07'; c = 0;
  for select v.id from vex v with lock into :i do c = c + 1;
  suspend;
end^
set term ;^
select 'WM08' q, count(*) c, sum(id) s, sum(k) sk, sum(j) sj, sum(x) sx, sum(n) sn, sum(char_length(s)) ss, sum(char_length(ci)) sc from p;
rollback;
select 'WM09' q, count(*) c, sum(id) s, sum(k) sk, sum(j) sj, sum(x) sx, sum(n) sn, sum(char_length(s)) ss, sum(char_length(ci)) sc from p;
set term ^;
execute block returns (q varchar(5), c int) as declare i int; begin
  q = 'WM10'; c = 0;
  for select v.id from vnx v where v.x = 1 with lock into :i do c = c + 1;
  suspend;
end^
set term ;^
select 'WM11' q, count(*) c, sum(id) s, sum(k) sk, sum(j) sj, sum(x) sx, sum(n) sn, sum(char_length(s)) ss, sum(char_length(ci)) sc from p;
rollback;
select 'WM12' q, count(*) c, sum(id) s, sum(k) sk, sum(j) sj, sum(x) sx, sum(n) sn, sum(char_length(s)) ss, sum(char_length(ci)) sc from p;
set term ^;
execute block returns (q varchar(5), c int) as declare i int; begin
  q = 'WM13'; c = 0;
  for select p.id from p where p.x = 1 and p.k in (select d.k from d) and not exists (select 1 from c where c.j = p.j and c.x = 5) with lock into :i do c = c + 1;
  suspend;
end^
set term ;^
select 'WM14' q, count(*) c, sum(id) s, sum(k) sk, sum(j) sj, sum(x) sx, sum(n) sn, sum(char_length(s)) ss, sum(char_length(ci)) sc from p;
rollback;
select 'WM15' q, count(*) c, sum(id) s, sum(k) sk, sum(j) sj, sum(x) sx, sum(n) sn, sum(char_length(s)) ss, sum(char_length(ci)) sc from p;
drop view vex; drop view vnx;
commit;
