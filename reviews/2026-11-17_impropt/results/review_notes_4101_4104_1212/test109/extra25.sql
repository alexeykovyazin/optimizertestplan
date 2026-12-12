set heading off;
select 'X01', count(*), sum(t2.id) from t1 join t2 on t2.t1_id = t1.id where exists (select 1 from t3 where t3.t2_id = t2.id or t1.a = 3);
select 'X02', count(*), sum(t2.id) from t1 join t2 on t2.t1_id = t1.id where exists (select 1 from t3 where t3.t2_id = t2.id and (t1.a = 3 or t2.v = 1));
select 'X03', count(*), sum(t2.id) from t1 join t2 on t2.t1_id = t1.id where not exists (select 1 from t3 where t3.t2_id = t2.id or t1.a = 3);
select 'X04', count(*), sum(t2.id) from t1 join t2 on t2.t1_id = t1.id where not exists (select 1 from t3 where t3.t2_id = t2.id and t2.v = t1.b);
select 'X05', count(*), sum(t2.id) from t1 join t2 on t2.t1_id = t1.id and t2.v < t1.b where not exists (select 1 from t3 where t3.t2_id = t2.id);
select 'X06', count(*), sum(t2.id) from t1 join t2 on t1.a < t2.v where t1.id < 20 and not exists (select 1 from t3 where t3.t2_id = t2.id and t1.b = 2);
select 'X07', count(*), sum(t2.id) from t1 join t2 on t2.t1_id = t1.id join d on d.id = t1.a where not exists (select 1 from t3 where t3.w = d.id and t1.b = 2 and t2.v = 5);
select 'X08', count(*), sum(t2.id) from t1 join t2 on t2.t1_id = t1.id join d on d.id = t1.a where exists (select 1 from t3 where t3.w = d.id and t1.b = 2 and t2.v = 5);
select 'X09', count(*), sum(t1.id) from t1 where t1.a not in (select t3.w from t3 where t3.id < 30 and t1.b = 2);
select 'X10', count(*), sum(t1.id) from t1 where t1.n not in (select t2.k from t2 where t2.id < 30);
select 'X11', count(*), sum(t2.id) from t1 join t2 on t2.t1_id = t1.id where t1.a in (select t3.w from t3 where t3.id < 30) and t2.v in (select d.id from d where d.id < 5);
select 'X12', count(*), sum(t2.id) from t1 join t2 on t2.t1_id = t1.id where exists (select 1 from t3 where t3.w = t1.a and t3.id < 30) and not exists (select 1 from d where d.id = t2.v and t1.b = 1);
select 'X13', count(*), sum(t2.id) from t1 left join t2 on t2.t1_id = t1.id where not exists (select 1 from t3 where t3.t2_id = t2.id and t1.a = 3);
select 'X14', count(*), sum(t2.id) from (t1 join t2 on t2.t1_id = t1.id) join t3 on t3.t2_id = t2.id where not exists (select 1 from d where d.id = t3.w and t1.a = 3 and t2.v = 1);
select 'X15', count(*), sum(q.id) from (select t2.id, t1.a from t1 join t2 on t2.t1_id = t1.id where not exists (select 1 from t3 where t3.t2_id = t2.id and t1.a = 3) rows 100000) q;
select 'X16', count(*), sum(t1.id) from t1 where not exists (select 1 from t2 join t3 on t3.t2_id = t2.id where t2.t1_id = t1.id and t1.a = 3);
select 'X17', count(*), sum(t1.id) from t1 where exists (select 1 from t2 join t3 on t3.t2_id = t2.id where t2.t1_id = t1.id and t1.a = 3);
select 'X18', count(*), sum(t1.id) from t1 where not exists (select 1 from (select t1_id, count(*) c from t2 group by t1_id) g where g.t1_id = t1.id and t1.a = 3);
select 'X19', count(*), sum(t1.id) from t1 where exists (select 1 from (select t1_id, count(*) c from t2 group by t1_id) g where g.t1_id = t1.id and t1.a > 3 and g.c > t1.b);
select 'X20', count(*), sum(t1.id), sum(g.c) from t1 join (select t1_id, count(*) c from t2 group by t1_id) g on g.t1_id = t1.id and g.c > t1.b where t1.a in (3, 4);
set term ^;
execute block returns (tag varchar(5), n bigint, s bigint) as declare v int = 2; declare w int = 3; begin
  select count(*), sum(t1.id) from t1 left join (select t1_id, count(*) c from t2 group by t1_id) g on g.t1_id = t1.id and g.c > :v where t1.a = :w into :n, :s;
  tag = 'X21'; suspend;
  select count(*), sum(t1.id) from t1 join (select t1_id kx, v px from t2 union all select t2_id, w from t3) g on g.kx = t1.id and g.px > :v where t1.a = :w into :n, :s;
  tag = 'X22'; suspend;
  select count(*), sum(t1.id) from t1 join (select t1_id kx, row_number() over (order by id) px from t2) g on g.kx = t1.id and g.px > :v where t1.a = :w into :n, :s;
  tag = 'X23'; suspend;
  select count(*), sum(t1.id) from t1 where t1.a = :w and exists (select 1 from (select t1_id kx, count(*) px from t2 group by t1_id) g where g.kx = t1.id and g.px > :v) into :n, :s;
  tag = 'X24'; suspend;
  select count(*), sum(t1.id) from t1 join (select distinct t1_id kx, v px from t2) g on g.kx = t1.id and g.px > :v where t1.a = :w into :n, :s;
  tag = 'X25'; suspend;
end^
set term ;^
