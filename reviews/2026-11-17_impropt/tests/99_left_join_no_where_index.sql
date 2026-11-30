-- Test 99: a LEFT JOIN by an indexed key with no WHERE must navigate by the index of the key.
-- The optimizer note 4.76: a left join is lifted into the join order of its RSE, the condition of the join
-- is kept apart from the conjuncts of the RSE.
-- The defect (hqbird 80410e4b1a): a table gets its index descriptions when the RSE has conjuncts, a sort or
-- an aggregate. The condition of a lifted join is not a conjunct of the RSE: with no WHERE the null-supplying
-- table had no indices. When the hash join was not taken (FIRST), the table was read whole for every row
-- of the preserved side: PLAN JOIN (PA NATURAL, PB NATURAL), 41 277 fetches for 3 rows instead of 33.
-- The alias "tstsqc" must have SubQueryConversion = true in databases.conf (the defect does not depend on it).
-- Expected plans: "PB INDEX (RDB$PRIMARY1)" in X01, X02, X03 and X04.
-- Expected rows: X01, X02, X03 (1, b6) (2, b7) (3, b8); X04 3 3; X05 20000 19995.
-- The build with the defect: "PB NATURAL" under JOIN in X01 and X04.
set bail off;
set names utf8;
create database 'tstsqc' user SYSDBA default character set utf8;
create table pb (id int not null primary key, name varchar(20));
create table pa (id int not null primary key, bid int);
commit;
set term ^;
execute block as
  declare i int = 1;
begin
  while (i <= 20000) do
  begin
    insert into pb values (:i, 'b' || :i);
    insert into pa values (:i, :i + 5);
    i = i + 1;
  end
end^
set term ;^
commit;
set plan on;
select first 3 'X01' q, pa.id, pb.name from pa left join pb on pb.id = pa.bid;
select first 3 'X02' q, pa.id, pb.name from pa left join pb on pb.id = pa.bid where pa.id > 0;
select first 3 'X03' q, pa.id, pb.name from pa left join pb on pb.id = pa.bid order by pa.id;
select 'X04' q, count(*) c, count(t.name) m from (select first 3 pa.id, pb.name from pa left join pb on pb.id = pa.bid) t;
select 'X05' q, count(*) c, count(pb.id) m from pa left join pb on pb.id = pa.bid and pb.id < 100000 where pa.id > 0;
commit;
drop database;
