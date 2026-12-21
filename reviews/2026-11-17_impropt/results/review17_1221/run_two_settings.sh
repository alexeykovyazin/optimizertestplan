#!/bin/bash
# run.sh <engine_dir> <sql>: the script on two databases - rv17_on (the conversion on) and rv17_off (sub-queries as they are)
ENG=$1; SQL=$2; W=/d/claude_work/impropt_scratch/rv17
C=$ENG/databases.conf
grep -q '^rv17_on ' $C || printf '\r\nrv17_on = D:/claude_work/impropt_scratch/rv17/on.fdb\r\n{\r\n\tSubQueryConversion = true\r\n\tTableExpressionJoinByCost = true\r\n\tExtendedStatistics = true\r\n\tShowExplainCardinality = true\r\n}\r\nrv17_off = D:/claude_work/impropt_scratch/rv17/off.fdb\r\n{\r\n\tSubQueryConversion = false\r\n\tExtendedStatistics = true\r\n\tShowExplainCardinality = true\r\n}\r\n' >> $C
for a in on off; do
  rm -f $W/$a.fdb
  ( cd $ENG && FIREBIRD=$(cygpath -w $PWD) ./isql.exe -q -user SYSDBA -password x <<EOS
create database 'rv17_$a';
EOS
  )
  ( cd $ENG && FIREBIRD=$(cygpath -w $PWD) ./isql.exe -q -user SYSDBA -password x rv17_$a -i $(cygpath -w $SQL) > $W/out_$a.txt 2>&1 )
done
paste <(grep -E '^(Q|N|IDS) ' $W/out_on.txt | awk '{print $2}' | paste - - ) <(grep -E '^(Q|N|IDS) ' $W/out_off.txt | awk '{print $2}' | paste - - ) | awk '{flag = ($2 == $4) ? "same" : "DIFF"; print $1, "on=" $2, "off=" $4, flag}'
