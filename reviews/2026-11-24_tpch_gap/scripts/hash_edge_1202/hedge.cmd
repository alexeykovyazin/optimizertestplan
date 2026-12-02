@echo off
rem hedge.cmd - the check of the hash edges of the join order search (the optimizer note 4.80).
rem One build (engine13_hedge.dll, branch v5.0-impr-opt-hash-edge), the setting JoinOrderHashEdges false and true.
rem 1. The plans of every query of the suites with the setting off (tag b) and on (tag l):
rem    E:\results\heall_main_b.csv, heall_main_l.csv, heall_horses_b.csv, heall_horses_l.csv.
rem 2. he_pick.py picks the queries whose plan differs and every DSB 072 query: E:\fbdata\he_exp_<suite>.json.
rem 3. The picked queries are timed: off, on, then on and off again (the order is turned over).
rem    Results: E:\results\he_<pass>_<suite>.csv, the passes are off1, on1, on2, off2.
rem 4. PostgreSQL in one process: every DSB 072 query, a warm-up and three rounds. E:\results\he_pg\ser_r<N>.
rem The settings of tpchgap8. Then f2 and the original config are put back.
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=%LOCALAPPDATA%\Programs\Python\Python313\python.exe
set CONF=E:\fb50-impropt\firebird.conf
set W=E:/fbdata/impropt_work
%PY% E:\fbdata\tg_mkconf8.py
if errorlevel 1 (echo CONF8 FAILED & goto :eof)
copy /y E:\fbdata\firebird_tg_par.conf E:\fbdata\firebird_tg_par_he0.conf >nul
echo.>> E:\fbdata\firebird_tg_par_he0.conf
echo JoinOrderHashEdges = false>> E:\fbdata\firebird_tg_par_he0.conf
copy /y E:\fbdata\firebird_horses.conf E:\fbdata\firebird_horses_ic.conf >nul
echo.>> E:\fbdata\firebird_horses_ic.conf
echo UseIntegrityConstraints = true>> E:\fbdata\firebird_horses_ic.conf
copy /y E:\fbdata\firebird_horses_ic.conf E:\fbdata\firebird_horses_ic_he0.conf >nul
echo JoinOrderHashEdges = false>> E:\fbdata\firebird_horses_ic_he0.conf

call :swap firebird_tg_par_he0.conf
%PY% -u E:\fbdata\lj_scan.py b main heall
call :swap firebird_horses_ic_he0.conf
%PY% -u E:\fbdata\lj_scan.py b horses heall
call :swap firebird_tg_par.conf
%PY% -u E:\fbdata\lj_scan.py l main heall
call :swap firebird_horses_ic.conf
%PY% -u E:\fbdata\lj_scan.py l horses heall
echo scan done %time%
%PY% E:\fbdata\he_pick.py E:\results
if errorlevel 1 (echo PICK FAILED & call E:\fbdata\wc_restore.cmd & goto :eof)

call :pass off1 firebird_tg_par_he0.conf
call :pass on1 firebird_tg_par.conf
call :pass on2 firebird_tg_par.conf
call :pass off2 firebird_tg_par_he0.conf
call E:\fbdata\wc_restore.cmd
echo FB PART DONE %time%

rem PGLOGIN (the job on the stand sets the PostgreSQL login here from a local file; the line is not in the repository)
set "LC_MESSAGES=C"
rmdir /s /q E:\results\he_pg 2>nul
set PGOPTIONS=-c max_parallel_workers_per_gather=0
for %%r in (0 1 2 3) do call :pground %%r
set PGOPTIONS=
echo HEDGEDONE
goto :eof

:pass
rem %1 = the tag of the pass, %2 = the config
call :swap %2
call :fb %1 tpch %W%/TPCH_SF1_FB5.FDB E:\bench\queries_hu
call :fb %1 jcch-norm %W%/JCCH_SF1_FB5.FDB E:\bench\queries_hu
call :fb %1 jcch-skew %W%/JCCH_SF1_FB5.FDB E:\bench\queries_hu
call :fb %1 dsb-s1 %W%/DSB_SF1_FB5.FDB E:\bench\queries_hu
call :fb %1 dsb-s2 %W%/DSB_SF1_FB5.FDB E:\bench\queries_hu
call :fb %1 ceb-imdb-regen %W%/imdb_xs.fdb E:\bench\queries
call :fb %1 job %W%/imdb_xs.fdb E:\bench\queries
call :fb %1 job-light %W%/imdb_xs.fdb E:\bench\queries
echo pass %1 done %time%
goto :eof

:fb
rem %1 = pass, %2 = suite, %3 = database, %4 = the root of the queries
if not exist E:\fbdata\he_exp_%2.json goto :eof
del /q E:\results\he_%1_%2.csv E:\results\he_%1_%2.log 2>nul
for %%i in (1 2) do call :fbone %1 %2 %3 %4
goto :eof

:fbone
%PY% -u E:\fbdata\tg_ab3.py --out E:\results\he_%1_%2.csv --expected E:\fbdata\he_exp_%2.json --db %3 --queries %4 --watchdog 200 --reps 3 >> E:\results\he_%1_%2.log 2>&1
sc query FB_impropt | findstr RUNNING >nul || (echo SERVER DOWN in %1 %2 & sc start FB_impropt >nul & ping -n 12 127.0.0.1 >nul)
goto :eof

:pground
rem %1 = round (0 is the warm-up)
mkdir E:\results\he_pg\ser_r%1
for %%s in (s1 s2) do for %%v in (01 02 03 04 05) do call :pgone %1 %%s dsb_072_%%v & call :pgone %1 %%s dsb_072_spj_%%v
goto :eof

:pgone
rem %1 = round, %2 = the scale of the parameters (s1 or s2), %3 = the query
if not exist E:\pgdumps\dsb-%2ref\q_%3.sql goto :eof
C:\pgsql\bin\psql.exe -U postgres -d dsb -A -t -q -f E:\pgdumps\dsb-%2ref\q_%3.sql > E:\results\he_pg\ser_r%1\%2_%3.csv 2> E:\results\he_pg\ser_r%1\%2_%3.err
goto :eof

:swap
rem %1 = the config; the engine is always engine13_hedge.dll
sc stop FB_impropt >nul
ping -n 15 127.0.0.1 >nul
copy /y E:\fbdata\engine13_hedge.dll E:\fb50-impropt\plugins\engine13.dll >nul
copy /y E:\fbdata\%1 %CONF% >nul
sc start FB_impropt >nul
ping -n 8 127.0.0.1 >nul
goto :eof
