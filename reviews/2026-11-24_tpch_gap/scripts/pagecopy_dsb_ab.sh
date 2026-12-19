#!/bin/bash
# DSB SF1 paired test of the page copy: for every query, page copy off (FB_PAGE_COPY=0) and on in turn,
# 3 times, 2 executions each. Times only (TQ_TRACE=0); page fetches come from a run with the trace session.
# usage: pagecopy_dsb_ab.sh <work folder with DSB_SF1_FB5.FDB> <firebird root> <folder bench/queries/dsb-s1>
# tq.py is the trace-based runner (see the report); "std" is the settings set of the stand.
W=${1:?work folder}; ROOT=${2:?firebird root}; Q=${3:?query folder}
T=tq.py
export FIREBIRD_TMP=$W TQ_DB=$W/DSB_SF1_FB5.FDB TQ_TRACE=0
rm -f $W/il_0.txt $W/il_1.txt
for r in 1 2 3; do
 for q in dsb_001_02 dsb_010_04 dsb_013_04 dsb_018_spj_03 dsb_019_02 dsb_023_01 dsb_025_04 dsb_030_04 dsb_039_02_2 dsb_050_01 dsb_054_05 dsb_059_02 dsb_064_02 dsb_065_04 dsb_072_03 dsb_075_03 dsb_084_01 dsb_085_01 dsb_091_03 dsb_092_05 dsb_099_02 dsb_100_04 dsb_101_05 dsb_102_03; do
  if [ $((r % 2)) = 1 ]; then o="0 1"; else o="1 0"; fi
  for m in $o; do FB_PAGE_COPY=$m python -u $T $ROOT std run2 $Q/$q.sql 2>&1 | grep -E "^(TIME|ERROR)" >> $W/il_$m.txt; done
 done; echo "rep $r $(date +%H:%M:%S)"
done; echo ILDONE
