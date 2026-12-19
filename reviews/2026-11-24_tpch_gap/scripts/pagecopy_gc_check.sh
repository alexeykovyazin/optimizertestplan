#!/bin/bash
# pagecopy_gc_check.sh <firebird root> <work folder> - does a reader that uses the data page copy
# collect garbage as before? Three cases: every record has an old version, 5 % of the records have
# one, 5 % of the records are deleted. For each case the table is read once with FB_PAGE_COPY=0 and
# once with the page copy; gstat shows the versions before and after. Both must show 0 versions after.
ROOT=$1; W=$2
export FIREBIRD=$ROOT
I=$ROOT/isql.exe; G=$ROOT/gstat.exe
[ -x "$I" ] || { I=$ROOT/bin/isql; G=$ROOT/bin/gstat; }
rm -f $W/GCBASE.FDB $W/GC_*.FDB
echo "create database '$W/GCBASE.FDB' page_size 8192;" | $I -q -user SYSDBA
$I -q -user SYSDBA $W/GCBASE.FDB <<'SQL'
create table g (id integer not null primary key, v integer not null, pad varchar(60) not null);
commit;
set term ^;
execute block as declare i integer = 0; begin
  while (i < 200000) do begin i = i + 1; insert into g values (:i, :i, 'row ' || :i || ' padding padding padding'); end
end^
set term ;^
commit;
SQL
ver() { $G -r -t G -user SYSDBA $1 | grep -E 'total records|total versions' | tr -s ' ' | tr '\n' ' '; echo; }
for case in all part del; do
  case $case in
    all) S="update g set v = v + 1;";;
    part) S="update g set v = v + 1 where mod(id, 20) = 0;";;
    del) S="delete from g where mod(id, 20) = 0;";;
  esac
  for m in 0 1; do
    D=$W/GC_${case}_$m.FDB; cp $W/GCBASE.FDB $D
    echo "$S commit;" | FB_PAGE_COPY=0 $I -q -user SYSDBA $D > /dev/null
    echo "== case $case, page copy $m"; echo -n "before: "; ver $D
    printf 'set stats on;\nselect count(*), sum(v) from g;\n' | FB_PAGE_COPY=$m $I -q -user SYSDBA $D 2>&1 |
      grep -E '^ +[0-9]|Fetches|Elapsed' | tr -s ' ' | tr '\n' ' '; echo
    echo -n "after:  "; ver $D
  done
done
