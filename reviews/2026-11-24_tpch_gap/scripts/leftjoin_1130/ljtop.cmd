@echo off
rem ljtop.cmd - the second TPC-H run of 30.11.2026 and ten queries with a LEFT JOIN.
rem The first run (tpchfull2.cmd) went while Windows optimized the disks after a restart of the stand.
rem 1. TPC-H SF1: the 19 fast queries on lt3 (the build of 27.11.2026), ljt (80410e4b1a, the tip) and ljf
rem    (3f50c8c21c, the tip with the fixes of pull request 89); the queries 17, 20 and 22 on ljf.
rem    Results: E:\results\tpchfull_<tag>_fast.csv, tags lt3d, ljtd, ljfd; E:\results\tpchfull_ljfd_slow.csv.
rem 2. Ten queries with a LEFT JOIN on ljb (f8e4e0ec2a, before the left join lift) and on ljf, then on
rem    PostgreSQL in one process. Results: E:\results\ljtop_<build>_<group>.csv, E:\results\ljtop_pg\ser_r<N>.
rem The settings of tpchgap8; the suite horses-fdb runs with the config of its own. Then f2 and the original
rem config are put back.
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=%LOCALAPPDATA%\Programs\Python\Python313\python.exe
set CONF=E:\fb50-impropt\firebird.conf
set W=E:/fbdata/impropt_work
%PY% E:\fbdata\tg_mkconf8.py
if errorlevel 1 (echo CONF8 FAILED & goto :eof)
copy /y E:\fbdata\firebird_horses.conf E:\fbdata\firebird_horses_ic.conf >nul
echo.>> E:\fbdata\firebird_horses_ic.conf
echo UseIntegrityConstraints = true>> E:\fbdata\firebird_horses_ic.conf

call :swap engine13_lt3.dll firebird_tg_par.conf
call :tpch lt3d fast 180 3
call :swap engine13_ljt.dll firebird_tg_par.conf
call :tpch ljtd fast 180 3
call :swap engine13_ljf.dll firebird_tg_par.conf
call :tpch ljfd fast 180 3
call :tpch ljfd slow 300 1
echo tpch done %time%

call :swap engine13_ljb.dll firebird_tg_par.conf
call :fb ljb tpch %W%/TPCH_SF1_FB5.FDB E:\bench\queries_hu
call :fb ljb jcch %W%/JCCH_SF1_FB5.FDB E:\bench\queries_hu
call :fb ljb dsb %W%/DSB_SF1_FB5.FDB E:\bench\queries_hu
call :swap engine13_ljb.dll firebird_horses_ic.conf
call :fb ljb horses %W%/horses.fdb E:\bench\queries
echo fb ljb done %time%
call :swap engine13_ljf.dll firebird_tg_par.conf
call :fb ljf tpch %W%/TPCH_SF1_FB5.FDB E:\bench\queries_hu
call :fb ljf jcch %W%/JCCH_SF1_FB5.FDB E:\bench\queries_hu
call :fb ljf dsb %W%/DSB_SF1_FB5.FDB E:\bench\queries_hu
call :swap engine13_ljf.dll firebird_horses_ic.conf
call :fb ljf horses %W%/horses.fdb E:\bench\queries
echo fb ljf done %time%
call E:\fbdata\wc_restore.cmd
echo FB PART DONE
rem (here the job sets the PostgreSQL login from a local file of the stand; the line is not in the repository)
set "LC_MESSAGES=C"
rmdir /s /q E:\results\ljtop_pg 2>nul
set PGOPTIONS=-c max_parallel_workers_per_gather=0
for %%r in (0 1 2 3) do call :pground ser %%r
set PGOPTIONS=
echo LJTOPDONE
goto :eof

:tpch
rem %1 = the tag of the results, %2 = fast or slow, %3 = the limit, %4 = the measured runs
if %2==fast del /q E:\results\tpchfull_%1_fast.csv E:\results\tpchfull_%1_fast.log 2>nul
if %2==slow del /q E:\results\tpchfull_%1_slow.csv E:\results\tpchfull_%1_slow.log 2>nul
for %%i in (1 2) do call :tpchone %1 %2 %3 %4
goto :eof

:tpchone
%PY% -u E:\fbdata\tg_ab3.py --out E:\results\tpchfull_%1_%2.csv --expected E:\fbdata\exp_tg_%2.json --db %W%/TPCH_SF1_FB5.FDB --queries E:\bench\queries_hu --watchdog %3 --reps %4 >> E:\results\tpchfull_%1_%2.log 2>&1
sc query FB_impropt | findstr RUNNING >nul || (echo SERVER DOWN in %1 %2 & sc start FB_impropt >nul & ping -n 12 127.0.0.1 >nul)
goto :eof

:fb
rem %1 = build, %2 = group, %3 = database, %4 = the root of the queries
del /q E:\results\ljtop_%1_%2.csv E:\results\ljtop_%1_%2.log 2>nul
for %%i in (1 2) do call :fbone %1 %2 %3 %4
goto :eof

:fbone
%PY% -u E:\fbdata\tg_ab3.py --out E:\results\ljtop_%1_%2.csv --expected E:\fbdata\lj_%2.json --db %3 --queries %4 --watchdog 200 --reps 3 >> E:\results\ljtop_%1_%2.log 2>&1
sc query FB_impropt | findstr RUNNING >nul || (echo SERVER DOWN in %1 %2 & sc start FB_impropt >nul & ping -n 12 127.0.0.1 >nul)
goto :eof

:pground
rem %1 = mode (ser), %2 = round (0 is the warm-up)
mkdir E:\results\ljtop_pg\%1_r%2
call :pgone %1 %2 tpch tpchref tpch_13
call :pgone %1 %2 jcch jcch-normref jcch_norm_13
call :pgone %1 %2 jcch jcch-skewref jcch_skew_13
call :pgone %1 %2 dsb dsb-s1ref dsb_040_03
call :pgone %1 %2 dsb dsb-s1ref dsb_040_spj_03
call :pgone %1 %2 dsb dsb-s1ref dsb_072_03
call :pgone %1 %2 dsb dsb-s1ref dsb_072_spj_03
call :pgone %1 %2 dsb dsb-s1ref dsb_075_03
goto :eof

:pgone
rem %1 = mode, %2 = round, %3 = database, %4 = the folder of the query, %5 = the query
C:\pgsql\bin\psql.exe -U postgres -d %3 -A -t -q -f E:\pgdumps\%4\q_%5.sql > E:\results\ljtop_pg\%1_r%2\%5.csv 2> E:\results\ljtop_pg\%1_r%2\%5.err
goto :eof

:swap
rem %1 = the engine file, %2 = the config
sc stop FB_impropt >nul
ping -n 15 127.0.0.1 >nul
copy /y E:\fbdata\%1 E:\fb50-impropt\plugins\engine13.dll >nul
copy /y E:\fbdata\%2 %CONF% >nul
sc start FB_impropt >nul
ping -n 8 127.0.0.1 >nul
goto :eof
