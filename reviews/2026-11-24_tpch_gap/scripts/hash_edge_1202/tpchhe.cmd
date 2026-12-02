@echo off
rem tpchhe.cmd - the full TPC-H SF1 run on the build with the hash edges of the join order search (note 4.80):
rem hedge2 = e60e2cea32, the branch v5.0-impr-opt-hash-edge (pull request 90).
rem Passes, in this order:
rem   ljfg  - ljf (3f50c8c21c, the build of the report of 30.11.2026), the 19 fast queries: the control of the stand;
rem   he2g  - hedge2, JoinOrderHashEdges = true (default): the 19 fast queries, then the queries 17, 20 and 22;
rem   he2x  - hedge2, JoinOrderHashEdges = false: the 19 fast queries;
rem   he2h  - hedge2, JoinOrderHashEdges = true: the 19 fast queries again (the order is turned over).
rem The 19 queries of exp_tg_fast.json: 1 warm-up and 3 measured runs, the limit 180 s.
rem The queries 17, 20 and 22 (exp_tg_slow.json): one run, the limit 300 s.
rem Results: E:\results\tpchfull_<tag>_fast.csv, E:\results\tpchfull_he2g_slow.csv.
rem The CPU time of Windows Defender (seconds since its start) is printed around every pass.
rem The settings of tpchgap8. Then f2 and the original config are put back.
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=%LOCALAPPDATA%\Programs\Python\Python313\python.exe
set CONF=E:\fb50-impropt\firebird.conf
set DB=E:/fbdata/impropt_work/TPCH_SF1_FB5.FDB
%PY% E:\fbdata\tg_mkconf8.py
if errorlevel 1 (echo CONF8 FAILED & goto :eof)
copy /y E:\fbdata\firebird_tg_par.conf E:\fbdata\firebird_tg_par_he0.conf >nul
echo.>> E:\fbdata\firebird_tg_par_he0.conf
echo JoinOrderHashEdges = false>> E:\fbdata\firebird_tg_par_he0.conf
call :swap engine13_ljf.dll firebird_tg_par.conf
call :tpch ljfg fast 180 3
call :swap engine13_hedge2.dll firebird_tg_par.conf
call :tpch he2g fast 180 3
call :tpch he2g slow 300 1
call :swap engine13_hedge2.dll firebird_tg_par_he0.conf
call :tpch he2x fast 180 3
call :swap engine13_hedge2.dll firebird_tg_par.conf
call :tpch he2h fast 180 3
call E:\fbdata\wc_restore.cmd
echo TPCHHEDONE %time%
goto :eof

:tpch
rem %1 = the tag of the results, %2 = fast or slow, %3 = the limit, %4 = the measured runs
del /q E:\results\tpchfull_%1_%2.csv E:\results\tpchfull_%1_%2.log 2>nul
powershell -NoProfile -Command "'defender cpu before %1 %2: ' + [int](Get-Process MsMpEng).CPU"
for %%i in (1 2) do call :tpchone %1 %2 %3 %4
powershell -NoProfile -Command "'defender cpu after %1 %2: ' + [int](Get-Process MsMpEng).CPU"
echo %1 %2 done %time%
goto :eof

:tpchone
%PY% -u E:\fbdata\tg_ab3.py --out E:\results\tpchfull_%1_%2.csv --expected E:\fbdata\exp_tg_%2.json --db %DB% --queries E:\bench\queries_hu --watchdog %3 --reps %4 >> E:\results\tpchfull_%1_%2.log 2>&1
sc query FB_impropt | findstr RUNNING >nul || (echo SERVER DOWN in %1 %2 & sc start FB_impropt >nul & ping -n 12 127.0.0.1 >nul)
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
