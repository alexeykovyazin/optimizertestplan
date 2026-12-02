@echo off
rem sjr.cmd - the build where EXISTS / NOT EXISTS with an equality and other conditions of the outer tables
rem becomes a semi-join / an anti-join (the optimizer note 4.84, engine13_sjr.dll) against the build before it
rem (engine13_sqg.dll, the note 4.83).
rem 1. DSB SF1, the template 094 (10 queries) and 5 control queries: the two builds one after another, three
rem    rounds, the order rotates. 1 warm-up and 3 measured runs, the limit of one run is 120 s.
rem    E:\results\sjr_ab_<build>_r<round>.csv
rem 2. TPC-H SF1, all the 22 queries: the two builds one after another, two rounds. The 19 queries of
rem    exp_tg_fast.json: 1 warm-up and 3 measured runs, the limit 180 s. The queries 17, 20 and 22
rem    (exp_tg_slow.json): one run, the limit 300 s. E:\results\sjr_tpch_<build>_r<round>_<fast|slow>.csv
rem 3. The full DSB run on the new build (suites dsb-s1 and dsb-s2, 465 queries) as in sqg.cmd.
rem    E:\results\sjr_fb_<suite>.csv
rem The settings of tpchgap8. After the run f2 and the original config are put back.
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=%LOCALAPPDATA%\Programs\Python\Python313\python.exe
set CONF=E:\fb50-impropt\firebird.conf
set W=E:/fbdata/impropt_work
%PY% E:\fbdata\tg_mkconf8.py
if errorlevel 1 (echo CONF8 FAILED & goto :eof)
%PY% E:\fbdata\sjr_mkexp.py
if errorlevel 1 (echo MKEXP FAILED & goto :eof)
for %%b in (sqg sjr) do call :ab %%b 1
for %%b in (sjr sqg) do call :ab %%b 2
for %%b in (sqg sjr) do call :ab %%b 3
echo AB PART DONE %time%
for %%b in (sqg sjr) do call :tpch %%b 1
for %%b in (sjr sqg) do call :tpch %%b 2
echo TPCH PART DONE %time%
call :swap sjr 8
call :fb dsb-s1
echo fb dsb-s1 done %time%
call :fb dsb-s2
echo fb dsb-s2 done %time%
call E:\fbdata\wc_restore.cmd
echo SJRDONE %time%
goto :eof

:swap
rem %1 = the engine file engine13_%1.dll, %2 = the rest before the pass, seconds + 1
sc stop FB_impropt >nul
ping -n 15 127.0.0.1 >nul
copy /y E:\fbdata\engine13_%1.dll E:\fb50-impropt\plugins\engine13.dll >nul
copy /y E:\fbdata\firebird_tg_par.conf %CONF% >nul
sc start FB_impropt >nul
ping -n %2 127.0.0.1 >nul
goto :eof

:ab
rem %1 = the build, %2 = the round
call :swap %1 41
del /q E:\results\sjr_ab_%1_r%2.csv E:\results\sjr_ab_%1_r%2.log 2>nul
%PY% -u E:\fbdata\tg_ab3.py --out E:\results\sjr_ab_%1_r%2.csv --expected E:\fbdata\exp_sjab.json --db %W%/DSB_SF1_FB5.FDB --queries E:\bench\queries_hu --watchdog 120 --reps 3 >> E:\results\sjr_ab_%1_r%2.log 2>&1
echo ab %1 r%2 done %time%
goto :eof

:tpch
rem %1 = the build, %2 = the round
call :swap %1 41
call :tpchone %1 %2 fast 180 3
call :tpchone %1 %2 slow 300 1
echo tpch %1 r%2 done %time%
goto :eof

:tpchone
rem %1 = the build, %2 = the round, %3 = fast or slow, %4 = the limit, %5 = the measured runs
del /q E:\results\sjr_tpch_%1_r%2_%3.csv E:\results\sjr_tpch_%1_r%2_%3.log 2>nul
%PY% -u E:\fbdata\tg_ab3.py --out E:\results\sjr_tpch_%1_r%2_%3.csv --expected E:\fbdata\exp_tg_%3.json --db %W%/TPCH_SF1_FB5.FDB --queries E:\bench\queries_hu --watchdog %4 --reps %5 >> E:\results\sjr_tpch_%1_r%2_%3.log 2>&1
sc query FB_impropt | findstr RUNNING >nul || (echo SERVER DOWN in tpch %1 r%2 %3 & sc start FB_impropt >nul & ping -n 12 127.0.0.1 >nul)
goto :eof

:fb
rem %1 = suite
del /q E:\results\sjr_fb_%1.csv E:\results\sjr_fb_%1.log 2>nul
for %%i in (1 2 3) do call :fbone %1
goto :eof

:fbone
%PY% -u E:\fbdata\tg_ab3.py --out E:\results\sjr_fb_%1.csv --expected E:\fbdata\exp_dsball_%1.json --db %W%/DSB_SF1_FB5.FDB --queries E:\bench\queries_hu --watchdog 120 --reps 3 >> E:\results\sjr_fb_%1.log 2>&1
sc query FB_impropt | findstr RUNNING >nul || (echo SERVER DOWN in %1 & sc start FB_impropt >nul & ping -n 12 127.0.0.1 >nul)
goto :eof
