@echo off
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=python
cd /d <STAND>
echo start %date% %time%
call :arm chg P5 1 60 "tpch jcch-norm jcch-skew"
call :arm chg B9 1 60 "tpch jcch-norm jcch-skew"
call :arm chg B9 1 60 "dsb-s2"
call :arm chg P5 1 60 "dsb-s2"
echo PART1 %time%
call :arm chg P5 1 60 "stats-ceb stats-ceb-subplans"
call :arm chg B9 1 60 "stats-ceb stats-ceb-subplans"
echo PART2 %time%
call :arm chg B9 1 60 "job-light job-complex"
call :arm chg P5 1 60 "job-light job-complex"
call :arm chg P5 1 60 "job"
call :arm chg B9 1 60 "job"
echo PART3 %time%
call :arm chg B9 1 60 "ceb-imdb-regen"
call :arm chg P5 1 60 "ceb-imdb-regen"
echo PART4 %time%
call :arm chg P5 1 60 "scale synthetic"
call :arm chg B9 1 60 "scale synthetic"
echo PART5 %time%
call :arm chg B9 1 60 "sqlstorm"
call :arm chg P5 1 60 "sqlstorm"
echo PART6 %time%
set T1="tpch jcch-norm jcch-skew dsb-s2 stats-ceb stats-ceb-single stats-ceb-subplans"
set T2="job job-light job-complex ceb-imdb-regen"
set T3="scale synthetic sqlstorm"
for %%r in (1 2) do call :round %%r
echo MAINEND %date% %time%
goto :eof

:round
for %%t in (T1 T2 T3) do call :pair %1 %%t
echo TOPROUND %1 %time%
goto :eof

:pair
call set LIST=%%%2%%
if %1==1 (call :arm top P5 %1 120 %LIST% & call :arm top B9 %1 120 %LIST%) else (call :arm top B9 %1 120 %LIST% & call :arm top P5 %1 120 %LIST%)
goto :eof

:arm
rem %1 = list and tag, %2 = arm, %3 = round, %4 = limit in seconds, %5 = suites
set TRY=0
:again
%PY% -u b27_run.py list_%1.json %1 %2 %3 %4 %~5
if %errorlevel%==3 (
  set /a TRY+=1
  echo restart after a server end, %2 %5
  ping -n 5 127.0.0.1 >nul
  goto again
)
echo arm %1 %2 round %3 %5 done %time%
goto :eof
