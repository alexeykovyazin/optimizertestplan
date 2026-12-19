-- pagecopy_early.sql - queries that stop early (FIRST) on the tables of pagecopy_demo_setup.sql.
-- Run by isql with FB_PAGE_COPY=0 and without it; compare Fetches and Elapsed time. The results must be equal.
set list on; select count(*) from child; select count(*) from child where id >= 0; set stats on;
select count(*) as full_1 from (select first 1 price from child);
select count(*) as full_8 from (select first 8 price from child);
select count(*) as full_9 from (select first 9 price from child);
select count(*) as full_100 from (select first 100 price from child);
select count(*) as full_1000 from (select first 1000 price from child);
select count(*) as idx_1 from (select first 1 price from child where id >= 500000 order by id);
select count(*) as idx_8 from (select first 8 price from child where id >= 500000 order by id);
select count(*) as idx_9 from (select first 9 price from child where id >= 500000 order by id);
select count(*) as idx_100 from (select first 100 price from child where id >= 500000 order by id);
select count(*) as idx_1000 from (select first 1000 price from child where id >= 500000 order by id);
set term ^;
execute block returns (loop_f1 bigint) as declare i integer = 0; declare x bigint; begin loop_f1 = 0; while (i < 200000) do begin i = i + 1; for select first 1 price from child into :x do loop_f1 = loop_f1 + 1; end suspend; end^
execute block returns (loop_f10 bigint) as declare i integer = 0; declare x bigint; begin loop_f10 = 0; while (i < 200000) do begin i = i + 1; for select first 10 price from child into :x do loop_f10 = loop_f10 + 1; end suspend; end^
execute block returns (loop_f100 bigint) as declare i integer = 0; declare x bigint; begin loop_f100 = 0; while (i < 20000) do begin i = i + 1; for select first 100 price from child into :x do loop_f100 = loop_f100 + 1; end suspend; end^
execute block returns (loop_i1 bigint) as declare i integer = 0; declare x bigint; begin loop_i1 = 0; while (i < 200000) do begin i = i + 1; for select first 1 price from child where id >= :i * 7 order by id into :x do loop_i1 = loop_i1 + 1; end suspend; end^
execute block returns (loop_i10 bigint) as declare i integer = 0; declare x bigint; begin loop_i10 = 0; while (i < 200000) do begin i = i + 1; for select first 10 price from child where id >= :i * 7 order by id into :x do loop_i10 = loop_i10 + 1; end suspend; end^
execute block returns (loop_i100 bigint) as declare i integer = 0; declare x bigint; begin loop_i100 = 0; while (i < 20000) do begin i = i + 1; for select first 100 price from child where id >= :i * 7 order by id into :x do loop_i100 = loop_i100 + 1; end suspend; end^
execute block returns (loop_k4 bigint) as declare i integer = 0; declare x bigint; begin loop_k4 = 0; while (i < 200000) do begin i = i + 1; for select price from child where parent_id = :i into :x do loop_k4 = loop_k4 + 1; end suspend; end^
