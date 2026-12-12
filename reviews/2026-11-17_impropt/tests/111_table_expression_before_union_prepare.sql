-- Test 111: a table expression joined to a union or an aggregate that stands after it in FROM, under
-- TableExpressionJoinByCost (the notes 4.103 and 4.107). Found on the queries of SQLStorm: 186 of 17936 queries
-- were not prepared under the switch, "bad BLR -- invalid stream".
-- The same tables are made in two databases:
--   "tstrv12"   - SubQueryConversion: the reference results;
--   "tstrv12te" - SubQueryConversion, TableExpressionJoinByCost.
-- Every query prints its tag and its sums; the sums of a tag are the same in the two databases.
--
-- The cause 1 (T1, T2, T3). A derived table with a limit, a sort or DISTINCT is an RSE of its own; the copy of
--    the condition of its join is in its trial copy. The copy got its pass2 at the end of the pass2 of the
--    expression - before the pass2 of the sources after it. A union and an aggregate have no format before
--    their pass2: the field of the condition could not be described.
--    T1 - a union after the expression; T2 - an aggregate; T3 - a derived table with a sub-query in the select
--    list (a union of one branch, "Materialize" in the plan).
-- The cause 2 (T4, T5, T6, T7). The condition of the join merged into the RSE above was visible to the sources
--    of the expression too (one list of the compile): an aggregate or a union inside a derived table with a
--    limit took the condition of the join of the derived table for its own.
--    T4 - a limit over an aggregate, a union after it; T5 - the same, an aggregate after it; T6 - DISTINCT over
--    a union; T7 - the shape of the SQLStorm query 10218 (three CTEs).
-- T8, T9 - the control: the union or the aggregate stands before the expression. These were prepared before.
set bail off;

create database 'tstrv12' user SYSDBA default character set utf8;
create table u (id int not null, rep int, grp int);
create table p (id int not null, owner int, score int);
create table c (id int not null, userid int, pid int);
commit;
set term ^;
execute block as declare i int = 1; begin
  while (i <= 2000) do begin
    insert into u values (:i, mod(:i * 7, 1000), mod(:i, 50) + 1);
    i = i + 1;
  end
  i = 1;
  while (i <= 6000) do begin
    insert into p values (:i, mod(:i * 13, 2000) + 1, mod(:i, 17));
    insert into c values (:i, mod(:i * 17, 2000) + 1, mod(:i * 5, 6000) + 1);
    i = i + 1;
  end
end^
set term ;^
commit;
alter table u add constraint u_pk primary key (id);
alter table p add constraint p_pk primary key (id);
alter table c add constraint c_pk primary key (id);
create index p_owner on p (owner);
create index c_userid on c (userid);
create index c_pid on c (pid);
commit;

set heading off;
select 'T1', count(*), sum(s.owner) from (select u.id userid from u order by u.rep desc, u.id fetch first 10 rows only) t
join (select p.owner from p union all select c.userid from c) s on t.userid = s.owner;
select 'T2', count(*), sum(s.n) from (select distinct u.id userid from u where u.rep > 900) t
join (select p.owner, count(*) n from p group by p.owner) s on t.userid = s.owner;
select 'T3', count(*), sum(s.cc) from (select u.id userid from u order by u.rep desc, u.id fetch first 10 rows only) t
join (select p.owner, (select count(*) from c where c.pid = p.id) cc from p) s on t.userid = s.owner;
select 'T4', count(*), sum(s.owner) from (select x.userid from (select u.grp userid, count(*) n from u group by u.grp) x
  order by x.n desc, x.userid fetch first 10 rows only) t
join (select p.owner from p union all select c.userid from c) s on t.userid = s.owner;
select 'T5', count(*), sum(s.n) from (select x.userid from (select u.grp userid, count(*) n from u group by u.grp) x
  order by x.n desc, x.userid fetch first 10 rows only) t
join (select p.owner, count(*) n from p group by p.owner) s on t.userid = s.owner;
select 'T6', count(*), sum(s.owner) from (select distinct x.userid from (select u.id userid from u where u.rep > 900
  union all select u.id from u where u.rep < 5) x) t
join (select p.owner from p union all select c.userid from c) s on t.userid = s.owner;
with userpostcounts as (
  select u.id as userid, u.rep, count(p.id) as postcount from u left join p on u.id = p.owner group by u.id, u.rep),
topusers as (
  select userid, rep, postcount from userpostcounts order by postcount desc nulls first, userid fetch first 10 rows only),
poststats as (
  select p.id as postid, p.score, (select count(*) from c where c.pid = p.id) as commentcount, p.owner
  from p join u on p.owner = u.id where p.score >= 3)
select 'T7', count(*), sum(t.commentcount), sum(t.score), sum(x.postcount) from topusers x join poststats t on x.userid = t.owner;
select 'T8', count(*), sum(s.owner) from (select p.owner from p union all select c.userid from c) s
join (select u.id userid from u order by u.rep desc, u.id fetch first 10 rows only) t on t.userid = s.owner;
select 'T9', count(*), sum(s.n) from (select p.owner, count(*) n from p group by p.owner) s
join (select x.userid from (select u.grp userid, count(*) n from u group by u.grp) x
  order by x.n desc, x.userid fetch first 10 rows only) t on t.userid = s.owner;
commit;

create database 'tstrv12te' user SYSDBA default character set utf8;
create table u (id int not null, rep int, grp int);
create table p (id int not null, owner int, score int);
create table c (id int not null, userid int, pid int);
commit;
set term ^;
execute block as declare i int = 1; begin
  while (i <= 2000) do begin
    insert into u values (:i, mod(:i * 7, 1000), mod(:i, 50) + 1);
    i = i + 1;
  end
  i = 1;
  while (i <= 6000) do begin
    insert into p values (:i, mod(:i * 13, 2000) + 1, mod(:i, 17));
    insert into c values (:i, mod(:i * 17, 2000) + 1, mod(:i * 5, 6000) + 1);
    i = i + 1;
  end
end^
set term ;^
commit;
alter table u add constraint u_pk primary key (id);
alter table p add constraint p_pk primary key (id);
alter table c add constraint c_pk primary key (id);
create index p_owner on p (owner);
create index c_userid on c (userid);
create index c_pid on c (pid);
commit;

set heading off;
select 'T1', count(*), sum(s.owner) from (select u.id userid from u order by u.rep desc, u.id fetch first 10 rows only) t
join (select p.owner from p union all select c.userid from c) s on t.userid = s.owner;
select 'T2', count(*), sum(s.n) from (select distinct u.id userid from u where u.rep > 900) t
join (select p.owner, count(*) n from p group by p.owner) s on t.userid = s.owner;
select 'T3', count(*), sum(s.cc) from (select u.id userid from u order by u.rep desc, u.id fetch first 10 rows only) t
join (select p.owner, (select count(*) from c where c.pid = p.id) cc from p) s on t.userid = s.owner;
select 'T4', count(*), sum(s.owner) from (select x.userid from (select u.grp userid, count(*) n from u group by u.grp) x
  order by x.n desc, x.userid fetch first 10 rows only) t
join (select p.owner from p union all select c.userid from c) s on t.userid = s.owner;
select 'T5', count(*), sum(s.n) from (select x.userid from (select u.grp userid, count(*) n from u group by u.grp) x
  order by x.n desc, x.userid fetch first 10 rows only) t
join (select p.owner, count(*) n from p group by p.owner) s on t.userid = s.owner;
select 'T6', count(*), sum(s.owner) from (select distinct x.userid from (select u.id userid from u where u.rep > 900
  union all select u.id from u where u.rep < 5) x) t
join (select p.owner from p union all select c.userid from c) s on t.userid = s.owner;
with userpostcounts as (
  select u.id as userid, u.rep, count(p.id) as postcount from u left join p on u.id = p.owner group by u.id, u.rep),
topusers as (
  select userid, rep, postcount from userpostcounts order by postcount desc nulls first, userid fetch first 10 rows only),
poststats as (
  select p.id as postid, p.score, (select count(*) from c where c.pid = p.id) as commentcount, p.owner
  from p join u on p.owner = u.id where p.score >= 3)
select 'T7', count(*), sum(t.commentcount), sum(t.score), sum(x.postcount) from topusers x join poststats t on x.userid = t.owner;
select 'T8', count(*), sum(s.owner) from (select p.owner from p union all select c.userid from c) s
join (select u.id userid from u order by u.rep desc, u.id fetch first 10 rows only) t on t.userid = s.owner;
select 'T9', count(*), sum(s.n) from (select p.owner, count(*) n from p group by p.owner) s
join (select x.userid from (select u.grp userid, count(*) n from u group by u.grp) x
  order by x.n desc, x.userid fetch first 10 rows only) t on t.userid = s.owner;
commit;
