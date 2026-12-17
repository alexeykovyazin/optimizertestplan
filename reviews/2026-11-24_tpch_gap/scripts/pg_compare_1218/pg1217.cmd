@echo off
rem pg1217.cmd - PostgreSQL 17.5 timing of TPC-H SF1 and DSB SF1 (17.12.2026), for the comparison with the
rem Firebird builds of the job p129ab.cmd. It waits for the end of p129re.cmd (P129REDONE in E:\results\p129re.log),
rem so the two DBMS never run at the same time.
rem TPC-H: parallel mode (the server defaults) and one process (max_parallel_workers_per_gather = 0), a warm-up
rem round 0 and three measured rounds of 20 queries; queries 17 and 20 (they do not end in 1800 s) - one run in
rem one process with a 300 s limit; then EXPLAIN ANALYZE plans in both modes. Results: E:\results\pg1217\tpch\.
rem DSB: one process, a warm-up round 0 and three measured rounds of all queries except the templates 032, 081
rem and 092 (minutes per query); these three templates - one run each, the 300 s limit of the query files.
rem Results: E:\results\pg1217\dsbfull_pg\ser_r<N>\ and ser_slow\ (the layout of dsb_table.py).
set PY=%LOCALAPPDATA%\Programs\Python\Python313\python.exe
set R=E:\results\pg1217
set PSQL=C:\pgsql\bin\psql.exe
:wait
findstr /c:P129REDONE E:\results\p129re.log >nul 2>nul && goto run
ping -n 61 127.0.0.1 >nul
goto wait
:run
echo start %date% %time%
ping -n 31 127.0.0.1 >nul
if exist %R% rd /s /q %R%
md %R%\tpch\sql
md %R%\dsbfull_pg\ser_slow
rem PGLOGIN (the job on the stand sets the PostgreSQL login here from a local file; the line is not in the repository)
set "LC_MESSAGES=C"
%PSQL% -U postgres -d tpch -A -q -f E:\fbdata\tg_pginfo.sql > %R%\pginfo.txt 2>&1
%PY% E:\fbdata\pg1217.py prep
set PGOPTIONS=
for %%r in (0 1 2 3) do call :tround par %%r
echo tpch par done %time%
set PGOPTIONS=-c max_parallel_workers_per_gather=0
for %%r in (0 1 2 3) do call :tround ser %%r
echo tpch ser done %time%
md %R%\tpch\ser_rslow
for %%q in (17 20) do %PSQL% -U postgres -d tpch -A -t -q -f %R%\tpch\sql\q_tpch_%%q.sql > %R%\tpch\ser_rslow\q_tpch_%%q.csv 2> %R%\tpch\ser_rslow\q_tpch_%%q.err
echo tpch 17 20 done %time%
set PGOPTIONS=
call :tplans par
set PGOPTIONS=-c max_parallel_workers_per_gather=0
call :tplans ser
echo tpch plans done %time%
for %%r in (0 1 2 3) do call :dround %%r
for %%t in (081 092 032) do call :dslow %%t
echo dsb slow done %time%
set PGOPTIONS=
rem PGLOGOUT (the job clears the login here)
%PY% E:\fbdata\pg1217.py sum
echo PG1217DONE %date% %time%
goto :eof

:tround
rem %1 = mode, %2 = round (0 is the warm-up)
md %R%\tpch\%1_r%2
for %%f in (E:\pgdumps\tpchref\q_tpch_*.sql) do call :tone %%f %%~nf %1_r%2
goto :eof

:tone
if "%2"=="q_tpch_17" goto :eof
if "%2"=="q_tpch_20" goto :eof
%PSQL% -U postgres -d tpch -A -t -q -f %1 > %R%\tpch\%3\%2.csv 2> %R%\tpch\%3\%2.err
goto :eof

:tplans
md %R%\tpch\plan_%1
for %%f in (%R%\tpch\sql\pe_tpch_*.sql) do %PSQL% -U postgres -d tpch -A -t -q -f %%f > %R%\tpch\plan_%1\%%~nf.json 2> %R%\tpch\plan_%1\%%~nf.err
goto :eof

:dround
rem %1 = round (0 is the warm-up)
md %R%\dsbfull_pg\ser_r%1
for %%f in (E:\pgdumps\dsb-s1ref\q_*.sql) do call :done1 %1 s1 %%~nf
for %%f in (E:\pgdumps\dsb-s2ref\q_*.sql) do call :done1 %1 s2 %%~nf
echo dsb round %1 done %time%
goto :eof

:done1
rem %1 = round, %2 = the scale of the parameters (s1 or s2), %3 = the name of the query file (q_<query>)
echo %3| findstr /c:"dsb_032_0" /c:"dsb_081_0" /c:"dsb_092_0" >nul && goto :eof
set QN=%3
%PSQL% -U postgres -d dsb -A -t -q -f E:\pgdumps\dsb-%2ref\%3.sql > %R%\dsbfull_pg\ser_r%1\%2_%QN:~2%.csv 2> %R%\dsbfull_pg\ser_r%1\%2_%QN:~2%.err
goto :eof

:dslow
rem %1 = the template; one run of each query of both scales
for %%s in (s1 s2) do for %%v in (01 02 03 04 05) do %PSQL% -U postgres -d dsb -A -t -q -f E:\pgdumps\dsb-%%sref\q_dsb_%1_%%v.sql > %R%\dsbfull_pg\ser_slow\%%s_dsb_%1_%%v.csv 2> %R%\dsbfull_pg\ser_slow\%%s_dsb_%1_%%v.err
echo dsb slow %1 done %time%
goto :eof
