@echo off
rem scm.cmd - the build where the cache of the results of a sub-query keeps the results in chunks of memory and
rem takes its limit from the setting SubQueryCacheMemory (the optimizer note 4.87, engine13_scm.dll) against the
rem build before it (engine13_ujp.dll, the note 4.86).
rem 1. TPC-H SF1 Q17 and Q20 on the new build through isql (the plan, the records read per table, the peak of the
rem    memory of the attachment), and the same queries written as a join with a derived table with GROUP BY.
rem    E:\results\scm_scm_<query>.txt
rem 2. DSB SF1, suite dsb-s1: the templates 001, 030, 032, 081, 092 (25 queries) and 6 control queries: the two
rem    builds one after another, three rounds, the order rotates. 1 warm-up and 3 measured runs, the limit 120 s.
rem    E:\results\scm_ab_<build>_r<round>.csv
rem 3. TPC-H SF1, the 19 queries of exp_tg_fast.json: the two builds one after another, two rounds, 1 warm-up and
rem    3 measured runs, the limit 180 s. The queries 17, 20 and 22 (exp_tg_slow.json) on the new build only, 1
rem    warm-up and 3 measured runs, the limit 300 s. E:\results\scm_tpch_<build>_r<round>_<fast|slow>.csv
rem 4. The full DSB run on the new build (suites dsb-s1 and dsb-s2, 465 queries) as in ujp.cmd, after 2 minutes
rem    of rest. E:\results\scm_fb_<suite>.csv
rem NOTE: in the run of 03.12.2026 the step "tpchone scm 2 slow" ran after the swap to the build ujp. Its file was
rem renamed to scm_tpch_ujp_r2_slow.csv (Q17 and Q20 pass the limit of 300 s there). scm3.cmd runs it on scm.
rem The settings of tpchgap8. After the run f2 and the original config are put back.
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=%LOCALAPPDATA%\Programs\Python\Python313\python.exe
set CONF=E:\fb50-impropt\firebird.conf
set W=E:/fbdata/impropt_work
for /f "delims=" %%l in ('findstr /b /c:"set ISQL=" E:\fbdata\s036.cmd') do %%l
set ISQL=%ISQL:imdb_fb5.fdb=TPCH_SF1_FB5.FDB%
%PY% E:\fbdata\tg_mkconf8.py
if errorlevel 1 (echo CONF8 FAILED & goto :eof)
%PY% E:\fbdata\scm_mkexp.py
if errorlevel 1 (echo MKEXP FAILED & goto :eof)
call :swap scm 41
for %%q in (q17 rw17 q20 rw20 q17 q20) do call :one scm %%q
echo ISQL PART DONE %time%
for %%b in (ujp scm) do call :ab %%b 1
for %%b in (scm ujp) do call :ab %%b 2
for %%b in (ujp scm) do call :ab %%b 3
echo AB PART DONE %time%
for %%b in (ujp scm) do call :tpch %%b 1
for %%b in (scm ujp) do call :tpch %%b 2
call :tpchone scm 2 slow 300 3
echo TPCH PART DONE %time%
call :swap scm 121
call :fb dsb-s1
echo fb dsb-s1 done %time%
call :fb dsb-s2
echo fb dsb-s2 done %time%
call E:\fbdata\wc_restore.cmd
echo SCMDONE %time%
goto :eof

:swap
rem %1 = the engine file engine13_%1.dll, %2 = the rest before the pass, seconds + 1
sc stop FB_impropt >nul
ping -n 15 127.0.0.1 >nul
copy /y E:\fbdata\engine13_%1.dll E:\fb50-impropt\plugins\engine13.dll >nul
copy /y E:\fbdata\firebird_tg_par.conf %CONF% >nul
sc start FB_impropt >nul
ping -n %2 127.0.0.1 >nul
echo swapped to %1 %time%
goto :eof

:one
rem %1 = the build, %2 = the script cap_%2.sql; the output of a repeated script is added to the same file
echo ==== %1 %2 %time% >> E:\results\scm_%1_%2.txt
%ISQL% -i E:\fbdata\cap_%2.sql >> E:\results\scm_%1_%2.txt 2>&1
echo %1 %2 done %time%
goto :eof

:ab
rem %1 = the build, %2 = the round
call :swap %1 41
del /q E:\results\scm_ab_%1_r%2.csv E:\results\scm_ab_%1_r%2.log 2>nul
%PY% -u E:\fbdata\tg_ab3.py --out E:\results\scm_ab_%1_r%2.csv --expected E:\fbdata\exp_scmab.json --db %W%/DSB_SF1_FB5.FDB --queries E:\bench\queries_hu --watchdog 120 --reps 3 >> E:\results\scm_ab_%1_r%2.log 2>&1
echo ab %1 r%2 done %time%
goto :eof

:tpch
rem %1 = the build, %2 = the round
call :swap %1 41
call :tpchone %1 %2 fast 180 3
echo tpch %1 r%2 done %time%
goto :eof

:tpchone
rem %1 = the build, %2 = the round, %3 = fast or slow, %4 = the limit, %5 = the measured runs
del /q E:\results\scm_tpch_%1_r%2_%3.csv E:\results\scm_tpch_%1_r%2_%3.log 2>nul
%PY% -u E:\fbdata\tg_ab3.py --out E:\results\scm_tpch_%1_r%2_%3.csv --expected E:\fbdata\exp_tg_%3.json --db %W%/TPCH_SF1_FB5.FDB --queries E:\bench\queries_hu --watchdog %4 --reps %5 >> E:\results\scm_tpch_%1_r%2_%3.log 2>&1
sc query FB_impropt | findstr RUNNING >nul || (echo SERVER DOWN in tpch %1 r%2 %3 & sc start FB_impropt >nul & ping -n 12 127.0.0.1 >nul)
goto :eof

:fb
rem %1 = suite
del /q E:\results\scm_fb_%1.csv E:\results\scm_fb_%1.log 2>nul
for %%i in (1 2 3) do call :fbone %1
goto :eof

:fbone
%PY% -u E:\fbdata\tg_ab3.py --out E:\results\scm_fb_%1.csv --expected E:\fbdata\exp_dsball_%1.json --db %W%/DSB_SF1_FB5.FDB --queries E:\bench\queries_hu --watchdog 120 --reps 3 >> E:\results\scm_fb_%1.log 2>&1
sc query FB_impropt | findstr RUNNING >nul || (echo SERVER DOWN in %1 & sc start FB_impropt >nul & ping -n 12 127.0.0.1 >nul)
goto :eof
