set bail on;
create database 'i9286' user SYSDBA page_size 16384;
-- Reconstruction of the fixture of the issue 9286 by its text (the attachment was not used)
create table kontrah (id_kontrah int not null primary key, niehandlowyw smallint not null, bazakontrah smallint not null, nazwa varchar(60));
create table wystgrktr (id_wystgrktr int not null primary key, id_kontrah int not null, id_rodzgrupktr int not null, id_grupakontrah int not null);
create table zest_grupakontrah_lista (id int not null primary key, id_grupakontrah int not null, id_grupakontrahnal int not null);
commit;
set term ^;
execute block as
  declare i int = 0;
begin
  while (i < 210000) do
  begin
    i = i + 1;
    -- NIEHANDLOWYW = 0 in 6 of 7 rows; BAZAKONTRAH = 0 in 90 % of the rows, 1 .. 9 in the rest
    insert into kontrah values (:i, iif(mod(:i, 7) = 0, 1, 0), iif(mod(:i, 10) = 0, 1 + mod(:i / 10, 9), 0), 'kontrahent ' || :i);
    -- three groups of every row: kind 10001 has 120 groups of 1 750 rows
    insert into wystgrktr values (:i * 3 - 2, :i, 10001, 20000 + mod(:i, 120));
    insert into wystgrktr values (:i * 3 - 1, :i, 10002, 30000 + mod(:i, 300));
    insert into wystgrktr values (:i * 3, :i, 10003, 40000 + mod(:i, 1000));
  end
  -- 47 groups of 4 members: 188 rows
  i = 0;
  while (i < 188) do
  begin
    insert into zest_grupakontrah_lista values (:i + 1, 10001 + :i / 4, 20000 + mod(:i, 120));
    i = i + 1;
  end
end^
set term ;^
commit;
create index kontrah_baza on kontrah (bazakontrah);
create index wgk_kontrah on wystgrktr (id_kontrah);
create index wgk_rodz on wystgrktr (id_rodzgrupktr);
create index wgk_grupa on wystgrktr (id_grupakontrah);
create index zgkl_grupa on zest_grupakontrah_lista (id_grupakontrah);
create index zgkl_nal on zest_grupakontrah_lista (id_grupakontrahnal);
commit;
-- the minimal control of the pull request 9411
create table small_t (id int not null primary key, code int not null);
create table big_t (id int not null primary key, small_id int not null, flag1 int not null, flag2 int not null);
-- the QA test gh_9286
create table t_c1 (id bigint primary key, j int, b int);
create table t_c2 (id bigint primary key, k int);
commit;
set term ^;
execute block as
  declare i int = 0;
begin
  while (i < 50) do begin i = i + 1; insert into small_t values (:i, :i); end
  i = 0;
  while (i < 50000) do begin i = i + 1; insert into big_t values (:i, 1 + mod(:i, 50), mod(:i / 50, 1000), mod(:i / 7, 1000)); end
  i = 0;
  while (i < 20000) do begin i = i + 1; insert into t_c1 values (:i, mod(:i, 100), mod(:i, 3000)); insert into t_c2 values (:i, mod(:i, 500)); end
end^
set term ;^
commit;
create unique index idx_small_code on small_t (code);
alter table big_t add constraint fk_big_small foreign key (small_id) references small_t (id);
create index t_c1_j on t_c1(j);
create index t_c2_k on t_c2(k);
commit;
set term ^;
execute block as
  declare n varchar(63);
begin
  for select rdb$index_name from rdb$indices where coalesce(rdb$system_flag, 0) = 0 into :n do
    execute statement 'set statistics index ' || trim(:n);
end^
set term ;^
commit;
