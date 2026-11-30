set bail off;
create index dd_week_tmp on date_dim (d_week_seq);
commit;
