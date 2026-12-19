-- pagecopy_demo.sql - queries that show the data page copy (branch feature/singlepage). No PLAN clause:
-- every plan is the choice of the optimizer of the branch. Run by pagecopy_demo.py with FB_PAGE_COPY=0
-- (old way) and without it (page copy); compare "Fetches" and "Elapsed time".
set list on;
select count(*) as warm_up_1 from child;
select count(*) as warm_up_2 from parent;
select count(*) as warm_up_3 from child where parent_id >= 0;
set plan on;
set stats on;

-- 1. full scan, nothing but the record count
select 'q1' as q, count(*) from child;

-- 2. full scan with a condition that few records pass
select 'q2' as q, count(*), sum(price * qty) from child where qty < 3 and price < 1000;

-- 3. full scan and aggregation by groups
select 'q3' as q, count(*), sum(s) from (select line, sum(price) as s from child group by line);

-- 4. full scans of two tables, join by key (the optimizer chooses the join method)
select 'q4' as q, count(*), sum(c.price) from parent p join child c on c.parent_id = p.id where p.grp < 50;

-- 5. range of the primary key: records in the order of their pages
select 'q5' as q, count(*), sum(price) from child where id between 1 and 600000;

-- 6. range of the foreign key: 4 records of every parent, stored together
select 'q6' as q, count(*), sum(price) from child where parent_id between 100000 and 250000;

-- 7. index lookups, one per outer record: the children of 20 000 parents
select 'q7' as q, count(*), sum(c.price) from parent p join child c on c.parent_id = p.id
  where p.id between 200000 and 219999;

-- 8. records in index order
select 'q8' as q, count(*), sum(price) from (select first 1000000 price from child order by id);
