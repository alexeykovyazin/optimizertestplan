@echo off
rem dsbfull.cmd - the full DSB SF1 run (suites dsb-s1 and dsb-s2, 465 queries) on the build with the hash edges
rem of the join order search (hedge2 = e60e2cea32, the tip of v5.0-impr-opt after pull request 91), then the same
rem queries on PostgreSQL in one process.
rem Firebird: every query gets 1 warm-up and 3 measured runs, the limit of one run is 120 s (a query whose
rem warm-up reaches the limit is not measured). Results: E:\results\dsbfull_fb_<suite>.csv.
rem PostgreSQL: max_parallel_workers_per_gather = 0, a warm-up round and three rounds, the limit of the query
rem files is 300 s. Results: E:\results\dsbfull_pg\ser_r<N>\<s1|s2>_<query>.csv.
rem The settings of tpchgap8. After the Firebird part f2 and the original config are put back.
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=%LOCALAPPDATA%\Programs\Python\Python313\python.exe
set CONF=E:\fb50-impropt\firebird.conf
set W=E:/fbdata/impropt_work
%PY% E:\fbdata\tg_mkconf8.py
if errorlevel 1 (echo CONF8 FAILED & goto :eof)
%PY% E:\fbdata\dsb_mkexp.py
if errorlevel 1 (echo MKEXP FAILED & goto :eof)
sc stop FB_impropt >nul
ping -n 15 127.0.0.1 >nul
copy /y E:\fbdata\engine13_hedge2.dll E:\fb50-impropt\plugins\engine13.dll >nul
copy /y E:\fbdata\firebird_tg_par.conf %CONF% >nul
sc start FB_impropt >nul
ping -n 8 127.0.0.1 >nul
call :fb dsb-s1
echo fb dsb-s1 done %time%
call :fb dsb-s2
echo fb dsb-s2 done %time%
call E:\fbdata\wc_restore.cmd
echo FB PART DONE %time%

rem PGLOGIN (the job on the stand sets the PostgreSQL login here from a local file; the line is not in the repository)
set "LC_MESSAGES=C"
rmdir /s /q E:\results\dsbfull_pg 2>nul
set PGOPTIONS=-c max_parallel_workers_per_gather=0
for %%r in (0 1 2 3) do call :pground %%r
set PGOPTIONS=
echo DSBFULLDONE %time%
goto :eof

:fb
rem %1 = suite
del /q E:\results\dsbfull_fb_%1.csv E:\results\dsbfull_fb_%1.log 2>nul
for %%i in (1 2 3) do call :fbone %1
goto :eof

:fbone
%PY% -u E:\fbdata\tg_ab3.py --out E:\results\dsbfull_fb_%1.csv --expected E:\fbdata\exp_dsball_%1.json --db %W%/DSB_SF1_FB5.FDB --queries E:\bench\queries_hu --watchdog 120 --reps 3 >> E:\results\dsbfull_fb_%1.log 2>&1
sc query FB_impropt | findstr RUNNING >nul || (echo SERVER DOWN in %1 & sc start FB_impropt >nul & ping -n 12 127.0.0.1 >nul)
goto :eof

:pground
rem %1 = round (0 is the warm-up)
mkdir E:\results\dsbfull_pg\ser_r%1
for %%f in (E:\pgdumps\dsb-s1ref\q_*.sql) do call :pgone %1 s1 %%~nf
for %%f in (E:\pgdumps\dsb-s2ref\q_*.sql) do call :pgone %1 s2 %%~nf
echo pg round %1 done %time%
goto :eof

:pgone
rem %1 = round, %2 = the scale of the parameters (s1 or s2), %3 = the name of the query file (q_<query>)
set QN=%3
C:\pgsql\bin\psql.exe -U postgres -d dsb -A -t -q -f E:\pgdumps\dsb-%2ref\%3.sql > E:\results\dsbfull_pg\ser_r%1\%2_%QN:~2%.csv 2> E:\results\dsbfull_pg\ser_r%1\%2_%QN:~2%.err
goto :eof
