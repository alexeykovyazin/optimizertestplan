@echo off
rem d72.cmd - DSB 072 (variant 3): why Firebird is 100 times slower than PostgreSQL.
rem Build ljf = 3f50c8c21c (the tip of v5.0-impr-opt with the fixes of pull request 89), the settings of tpchgap8.
rem 1. E:\results\d72_fb1.txt: the indices, the real row counts of the steps, the query as written, the query
rem    with the join order of PostgreSQL (an explicit plan and a derived table).
rem 2. E:\results\d72_fb2.txt: the query as written with JoinOrderDP = true.
rem 3. E:\results\d72_pg.txt: EXPLAIN (ANALYZE, BUFFERS) of PostgreSQL in one process.
rem Then f2 and the original config are put back.
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=%LOCALAPPDATA%\Programs\Python\Python313\python.exe
set CONF=E:\fb50-impropt\firebird.conf
for /f "delims=" %%l in ('findstr /b /c:"set ISQL=" E:\fbdata\s036.cmd') do %%l
set ISQL=%ISQL:imdb_fb5.fdb=DSB_SF1_FB5.FDB%
%PY% E:\fbdata\tg_mkconf8.py
if errorlevel 1 (echo CONF8 FAILED & goto :eof)
call :swap engine13_ljf.dll firebird_tg_par.conf
%ISQL% -i E:\fbdata\d72_fb1.sql > E:\results\d72_fb1.txt 2>&1
echo fb1 done %time%
call :swap engine13_ljf.dll firebird_tg_par_dp.conf
%ISQL% -i E:\fbdata\d72_fb2.sql > E:\results\d72_fb2.txt 2>&1
echo fb2 done %time%
call E:\fbdata\wc_restore.cmd
rem (here the job sets the PostgreSQL login from a local file of the stand; the line is not in the repository)
set "LC_MESSAGES=C"
set PGOPTIONS=-c max_parallel_workers_per_gather=0
C:\pgsql\bin\psql.exe -U postgres -d dsb -q -f E:\fbdata\d72_pe.sql > E:\results\d72_pg.txt 2>&1
set PGOPTIONS=
echo D72DONE
goto :eof

:swap
sc stop FB_impropt >nul
ping -n 15 127.0.0.1 >nul
copy /y E:\fbdata\%1 E:\fb50-impropt\plugins\engine13.dll >nul
copy /y E:\fbdata\%2 %CONF% >nul
sc start FB_impropt >nul
ping -n 8 127.0.0.1 >nul
goto :eof
