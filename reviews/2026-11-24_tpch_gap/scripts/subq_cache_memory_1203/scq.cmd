@echo off
rem scq.cmd - the DSB part of scn.cmd again, three rounds (3, 4, 5) after 2 minutes of rest: the stand was slow in
rem the round 1 of scn.cmd. The rest is scp.cmd:
rem Q17 and Q20 through isql on the two builds in turn (scm, sc2, sc2, scm): in scn.cmd the stand was slow
rem during the part 1. The output is added to E:\results\scn_<build>_<query>.txt. The rest is scn.cmd:
rem the build where SubQueryCacheMemory limits the stored results of all the sub-queries of a connection
rem together (engine13_sc2.dll) against the build where it was a limit per sub-query (engine13_scm.dll).
rem 1. The new build: TPC-H SF1 Q17 and Q20 through isql (the plan, the records read per table, the peak of the
rem    memory of the attachment), then the queries 17, 20 and 22 through the runner (one run, the limit 300 s).
rem    E:\results\scn_sc2_<query>.txt, E:\results\scn_tpch_sc2_r1_slow.csv
rem 2. DSB SF1, suite dsb-s1: the templates 001, 030, 032, 081, 092 (25 queries) and 6 control queries: the two
rem    builds one after another, two rounds, the order rotates. 1 warm-up and 3 measured runs, the limit 120 s.
rem    E:\results\scn_ab_<build>_r<round>.csv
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
ping -n 121 127.0.0.1 >nul
call :ab sc2 3
call :ab scm 3
call :ab scm 4
call :ab sc2 4
call :ab sc2 5
call :ab scm 5
echo AB2 DONE %time%
call E:\fbdata\wc_restore.cmd
echo SCQDONE %time%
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
echo ==== %1 %2 %time% >> E:\results\scn_%1_%2.txt
%ISQL% -i E:\fbdata\cap_%2.sql >> E:\results\scn_%1_%2.txt 2>&1
echo %1 %2 done %time%
goto :eof

:ab
rem %1 = the build, %2 = the round
call :swap %1 41
del /q E:\results\scn_ab_%1_r%2.csv E:\results\scn_ab_%1_r%2.log 2>nul
%PY% -u E:\fbdata\tg_ab3.py --out E:\results\scn_ab_%1_r%2.csv --expected E:\fbdata\exp_scmab.json --db %W%/DSB_SF1_FB5.FDB --queries E:\bench\queries_hu --watchdog 120 --reps 3 >> E:\results\scn_ab_%1_r%2.log 2>&1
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
del /q E:\results\scn_tpch_%1_r%2_%3.csv E:\results\scn_tpch_%1_r%2_%3.log 2>nul
%PY% -u E:\fbdata\tg_ab3.py --out E:\results\scn_tpch_%1_r%2_%3.csv --expected E:\fbdata\exp_tg_%3.json --db %W%/TPCH_SF1_FB5.FDB --queries E:\bench\queries_hu --watchdog %4 --reps %5 >> E:\results\scn_tpch_%1_r%2_%3.log 2>&1
sc query FB_impropt | findstr RUNNING >nul || (echo SERVER DOWN in tpch %1 r%2 %3 & sc start FB_impropt >nul & ping -n 12 127.0.0.1 >nul)
goto :eof

:fb
rem %1 = suite
del /q E:\results\scn_fb_%1.csv E:\results\scn_fb_%1.log 2>nul
for %%i in (1 2 3) do call :fbone %1
goto :eof

:fbone
%PY% -u E:\fbdata\tg_ab3.py --out E:\results\scn_fb_%1.csv --expected E:\fbdata\exp_dsball_%1.json --db %W%/DSB_SF1_FB5.FDB --queries E:\bench\queries_hu --watchdog 120 --reps 3 >> E:\results\scn_fb_%1.log 2>&1
sc query FB_impropt | findstr RUNNING >nul || (echo SERVER DOWN in %1 & sc start FB_impropt >nul & ping -n 12 127.0.0.1 >nul)
goto :eof
