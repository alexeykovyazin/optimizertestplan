set bail off;
set list on;
select 'PU00' q, count(*) c, sum(id) s, sum(k) sk, sum(j) sj, sum(x) sx, sum(n) sn, sum(char_length(s)) ss, sum(char_length(ci)) sc from p;
set term ^;
execute block as begin
  for select id from p where x = 1 as cursor c do update p set j = 5 where current of c;
end^
set term ;^
select 'PU01' q, count(*) c, sum(id) s, sum(k) sk, sum(j) sj, sum(x) sx, sum(n) sn, sum(char_length(s)) ss, sum(char_length(ci)) sc from p;
rollback;
set term ^;
execute block as begin
  for select id from p where exists (select 1 from d where d.k = p.k) as cursor c do update p set j = 5 where current of c;
end^
set term ;^
select 'PU02' q, count(*) c, sum(id) s, sum(k) sk, sum(j) sj, sum(x) sx, sum(n) sn, sum(char_length(s)) ss, sum(char_length(ci)) sc from p;
rollback;
set term ^;
execute block as begin
  for select id from p where not exists (select 1 from d where d.k = p.k) as cursor c do update p set j = 5 where current of c;
end^
set term ;^
select 'PU03' q, count(*) c, sum(id) s, sum(k) sk, sum(j) sj, sum(x) sx, sum(n) sn, sum(char_length(s)) ss, sum(char_length(ci)) sc from p;
rollback;
set term ^;
execute block as begin
  for select p.id from p left join d on d.k = p.k where d.k is null as cursor c do update p set j = 5 where current of c;
end^
set term ;^
select 'PU04' q, count(*) c, sum(id) s, sum(k) sk, sum(j) sj, sum(x) sx, sum(n) sn, sum(char_length(s)) ss, sum(char_length(ci)) sc from p;
rollback;
set term ^;
execute block as begin
  for select id from p where p.k not in (select d.k from d where d.k is not null and d.x = 1) as cursor c do update p set j = 5 where current of c;
end^
set term ;^
select 'PU05' q, count(*) c, sum(id) s, sum(k) sk, sum(j) sj, sum(x) sx, sum(n) sn, sum(char_length(s)) ss, sum(char_length(ci)) sc from p;
rollback;
set term ^;
execute block as begin
  for select id from p where exists (select 1 from d where d.k = p.k) as cursor c do delete from p where current of c;
end^
set term ;^
select 'PU06' q, count(*) c, sum(id) s, sum(k) sk, sum(j) sj, sum(x) sx, sum(n) sn, sum(char_length(s)) ss, sum(char_length(ci)) sc from p;
rollback;
select 'PU07' q, count(*) c, sum(id) s, sum(k) sk, sum(j) sj, sum(x) sx, sum(n) sn, sum(char_length(s)) ss, sum(char_length(ci)) sc from p;
