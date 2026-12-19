-- pagecopy_demo_setup.sql - tables for pagecopy_demo.sql (data page copy, branch feature/singlepage).
-- Run by pagecopy_demo.py. PARENT: 500 000 rows. CHILD: 2 000 000 rows, 4 per parent, stored in the order
-- of the parent key (as order lines are stored after their order).
set term ^;
create table parent (
  id integer not null,
  grp integer not null,
  amount bigint not null,
  name varchar(40) not null,
  constraint parent_pk primary key (id))^
create table child (
  id integer not null,
  parent_id integer not null,
  line integer not null,
  qty integer not null,
  price bigint not null,
  note varchar(40) not null,
  constraint child_pk primary key (id))^
commit^
execute block as
  declare i integer = 0;
  declare j integer;
  declare n integer = 0;
begin
  while (i < 500000) do
  begin
    i = i + 1;
    insert into parent (id, grp, amount, name) values (:i, mod(:i, 100), mod(:i * 7919, 10000), 'parent ' || :i);
    j = 0;
    while (j < 4) do
    begin
      j = j + 1;
      n = n + 1;
      insert into child (id, parent_id, line, qty, price, note)
        values (:n, :i, :j, mod(:n * 31, 50) + 1, mod(:n * 7919, 100000), 'line ' || :n);
    end
  end
end^
commit^
alter table child add constraint child_fk foreign key (parent_id) references parent (id)^
commit^
set term ;^
