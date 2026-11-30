set bail off;
set list on;
drop index dd_week_tmp;
commit;
select 'temporary index left' q, count(*) c from rdb$indices where rdb$index_name = 'DD_WEEK_TMP';
