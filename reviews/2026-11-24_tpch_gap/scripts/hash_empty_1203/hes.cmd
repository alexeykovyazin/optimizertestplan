@echo off
rem hes.cmd - the build where a hash join ends on an empty hashed side and reads the hashed sides first when
rem the first row of the leading stream costs more (the optimizer note 4.85, engine13_hes.dll) against the build
rem before it (engine13_sjr.dll, the note 4.84).
rem 1. DSB SF1, suite dsb-s1: the templates 023, 027 spj, 054, 059 (5 queries each) and 4 control queries: the
rem    two builds one after another, three rounds, the order rotates. 1 warm-up and 3 measured runs, the limit of
rem    one run is 120 s. E:\results\hes_ab_<build>_r<round>.csv
rem 2. TPC-H SF1, the 19 queries of exp_tg_fast.json: the two builds one after another, two rounds. 1 warm-up
rem    and 3 measured runs, the limit 180 s. E:\results\hes_tpch_<build>_r<round>.csv
rem 3. The full DSB run on the new build (suites dsb-s1 and dsb-s2, 465 queries) as in sjr.cmd.
rem    E:\results\hes_fb_<suite>.csv
rem The settings of tpchgap8. After the run f2 and the original config are put back.
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=%LOCALAPPDATA%\Programs\Python\Python313\python.exe
set CONF=E:\fb50-impropt\firebird.conf
set W=E:/fbdata/impropt_work
%PY% E:\fbdata\tg_mkconf8.py
if errorlevel 1 (echo CONF8 FAILED & goto :eof)
%PY% E:\fbdata\hes_mkexp.py
if errorlevel 1 (echo MKEXP FAILED & goto :eof)
for %%b in (sjr hes) do call :ab %%b 1
for %%b in (hes sjr) do call :ab %%b 2
for %%b in (sjr hes) do call :ab %%b 3
echo AB PART DONE %time%
for %%b in (sjr hes) do call :tpch %%b 1
for %%b in (hes sjr) do call :tpch %%b 2
echo TPCH PART DONE %time%
call :swap hes 8
call :fb dsb-s1
echo fb dsb-s1 done %time%
call :fb dsb-s2
echo fb dsb-s2 done %time%
call E:\fbdata\wc_restore.cmd
echo HESDONE %time%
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
del /q E:\results\hes_ab_%1_r%2.csv E:\results\hes_ab_%1_r%2.log 2>nul
%PY% -u E:\fbdata\tg_ab3.py --out E:\results\hes_ab_%1_r%2.csv --expected E:\fbdata\exp_hesab.json --db %W%/DSB_SF1_FB5.FDB --queries E:\bench\queries_hu --watchdog 120 --reps 3 >> E:\results\hes_ab_%1_r%2.log 2>&1
echo ab %1 r%2 done %time%
goto :eof

:tpch
rem %1 = the build, %2 = the round
call :swap %1 41
del /q E:\results\hes_tpch_%1_r%2.csv E:\results\hes_tpch_%1_r%2.log 2>nul
%PY% -u E:\fbdata\tg_ab3.py --out E:\results\hes_tpch_%1_r%2.csv --expected E:\fbdata\exp_tg_fast.json --db %W%/TPCH_SF1_FB5.FDB --queries E:\bench\queries_hu --watchdog 180 --reps 3 >> E:\results\hes_tpch_%1_r%2.log 2>&1
sc query FB_impropt | findstr RUNNING >nul || (echo SERVER DOWN in tpch %1 r%2 & sc start FB_impropt >nul & ping -n 12 127.0.0.1 >nul)
echo tpch %1 r%2 done %time%
goto :eof

:fb
rem %1 = suite
del /q E:\results\hes_fb_%1.csv E:\results\hes_fb_%1.log 2>nul
for %%i in (1 2 3) do call :fbone %1
goto :eof

:fbone
%PY% -u E:\fbdata\tg_ab3.py --out E:\results\hes_fb_%1.csv --expected E:\fbdata\exp_dsball_%1.json --db %W%/DSB_SF1_FB5.FDB --queries E:\bench\queries_hu --watchdog 120 --reps 3 >> E:\results\hes_fb_%1.log 2>&1
sc query FB_impropt | findstr RUNNING >nul || (echo SERVER DOWN in %1 & sc start FB_impropt >nul & ping -n 12 127.0.0.1 >nul)
goto :eof
