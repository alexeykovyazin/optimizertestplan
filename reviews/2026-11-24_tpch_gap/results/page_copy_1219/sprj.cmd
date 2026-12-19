@echo off
rem sprj.cmd - stand job of the data page copy on JOB-light (70 queries, database imdb_xs.fdb), then PostgreSQL.
rem It waits for the end of sprd.cmd (SPRDDONE in E:\results\sprd.log).
rem Firebird: build spr0 = page copy off, build spr4 = page copy on. Config firebird_rvy_all.conf, 3 rounds,
rem the order of the builds changes every round; every pass: 1 warm-up run and 1 measured run, the limit is 60 s.
rem Runner tg_ab4.py (statistics from a fbtracemgr trace session). Results: E:\results\sprj_<build>_r<round>.csv.
rem After the Firebird part the engine f2 and the original config are put back.
rem PostgreSQL 17.5, database imdb: one process (max_parallel_workers_per_gather = 0) and the server defaults,
rem a warm-up round 0 and three measured rounds. Results: E:\results\sprj_pg\<ser|par>_r<N>\<query>.csv.
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=%LOCALAPPDATA%\Programs\Python\Python313\python.exe
set CONF=E:\fb50-impropt\firebird.conf
:wait
findstr /c:SPRDDONE E:\results\sprd.log >nul 2>nul && goto run
ping -n 61 127.0.0.1 >nul
goto wait
:run
echo start %date% %time%
ping -n 31 127.0.0.1 >nul
del /q E:\fbdata\SPRJ.done 2>nul
call :pass spr0 1
call :pass spr4 1
call :pass spr4 2
call :pass spr0 2
call :pass spr0 3
call :pass spr4 3
call E:\fbdata\wc_restore.cmd
echo FB PART DONE %date% %time%
rem the PostgreSQL login is set here from a local file of the stand
set "LC_MESSAGES=C"
if exist E:\results\sprj_pg rd /s /q E:\results\sprj_pg
set PGOPTIONS=-c max_parallel_workers_per_gather=0
for %%r in (0 1 2 3) do call :pground ser %%r
set PGOPTIONS=
for %%r in (0 1 2 3) do call :pground par %%r
echo SPRJDONE %date% %time%
echo done > E:\fbdata\SPRJ.done
goto :eof

:swap
sc stop FB_impropt >nul
ping -n 15 127.0.0.1 >nul
copy /y E:\fbdata\engine13_%1.dll E:\fb50-impropt\plugins\engine13.dll >nul
copy /y E:\fbdata\firebird_rvy_all.conf %CONF% >nul
sc start FB_impropt >nul
fc /b E:\fbdata\engine13_%1.dll E:\fb50-impropt\plugins\engine13.dll >nul && echo swapped to %1 round %2 %time%
ping -n 21 127.0.0.1 >nul
goto :eof

:pass
rem %1 = build, %2 = round
call :swap %1 %2
del /q E:\results\sprj_%1_r%2.csv E:\results\sprj_%1_r%2.log 2>nul
%PY% -u E:\fbdata\tg_ab4.py --out E:\results\sprj_%1_r%2.csv --expected E:\fbdata\exp_p129_job-light.json --db E:/fbdata/impropt_work/imdb_xs.fdb --queries E:\bench\queries --watchdog 60 --warmup 1 --reps 1 >> E:\results\sprj_%1_r%2.log 2>&1
sc query FB_impropt | findstr RUNNING >nul || (echo SERVER DOWN in %1 round %2 & sc start FB_impropt >nul & ping -n 12 127.0.0.1 >nul)
echo %1 round %2 done %time%
goto :eof

:pground
rem %1 = mode (ser or par), %2 = round (0 is the warm-up)
mkdir E:\results\sprj_pg\%1_r%2
for %%f in (E:\pgdumps\job-lightref\q_*.sql) do call :pgone %1 %2 %%~nf
echo pg %1 round %2 done %time%
goto :eof

:pgone
rem %1 = mode, %2 = round, %3 = the name of the query file (q_<query>)
set QN=%3
C:\pgsql\bin\psql.exe -U postgres -d imdb -A -t -q -f E:\pgdumps\job-lightref\%3.sql > E:\results\sprj_pg\%1_r%2\%QN:~2%.csv 2> E:\results\sprj_pg\%1_r%2\%QN:~2%.err
goto :eof
