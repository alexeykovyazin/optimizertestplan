set bail off;
set names utf8;
create collation ucs for utf8 from unicode;
commit;
recreate table a (x varchar(10) character set utf8 collate ucs);
recreate table t (k varchar(10) character set utf8 collate unicode_ci);
recreate table ab (id integer, b blob sub_type text);
recreate table tb (b blob sub_type text);
commit;
insert into t values ('A');
insert into t values ('a');
insert into a values ('a');
insert into ab values (1, 'abc');
insert into tb values ('abc');
insert into tb values ('abc');
commit;
set list on;
-- X01 EXISTS with DISTINCT and a case-sensitive outer: 'a' exists in t -> 1 row
select 'X01' q, count(*) n from a where exists (select distinct t.k from t where t.k = a.x);
-- X02 the same, the other order of the rows
delete from t; insert into t values ('a'); insert into t values ('A'); commit;
select 'X02' q, count(*) n from a where exists (select distinct t.k from t where t.k = a.x);
-- X03 a blob IN a DISTINCT of blobs: 1 row
select 'X03' q, count(*) n from ab where ab.b in (select distinct tb.b from tb);
