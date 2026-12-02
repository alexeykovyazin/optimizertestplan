@echo off
rem sqg.cmd - the build with the cache of the results of a correlated scalar sub-query and its grouped form
rem (the optimizer note 4.83, engine13_sqg.dll) on DSB SF1.
rem 1. The three original queries of the templates 001, 081 and 032 by isql: every query runs twice in one
rem    session, the second run is the measurement. E:\results\sqg\<query>.txt
rem 2. The full DSB run (suites dsb-s1 and dsb-s2, 465 queries) as in dsbfull.cmd: 1 warm-up and 3 measured runs,
rem    the limit of one run is 120 s. E:\results\sqg_fb_<suite>.csv
rem The settings of tpchgap8. After the run f2 and the original config are put back.
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=%LOCALAPPDATA%\Programs\Python\Python313\python.exe
set CONF=E:\fb50-impropt\firebird.conf
set W=E:/fbdata/impropt_work
for /f "delims=" %%l in ('findstr /b /c:"set ISQL=" E:\fbdata\s036.cmd') do %%l
set ISQLX=%ISQL:imdb_fb5.fdb=DSB_SF1_FB5.FDB%
%PY% E:\fbdata\tg_mkconf8.py
if errorlevel 1 (echo CONF8 FAILED & goto :eof)
sc stop FB_impropt >nul
ping -n 20 127.0.0.1 >nul
copy /y E:\fbdata\engine13_sqg.dll E:\fb50-impropt\plugins\engine13.dll >nul
copy /y E:\fbdata\firebird_tg_par.conf %CONF% >nul
sc start FB_impropt >nul
ping -n 8 127.0.0.1 >nul
rmdir /s /q E:\results\sqg 2>nul
mkdir E:\results\sqg
for %%q in (o001_05 o081_02 o032_05 o094_02 o054_05) do call :one %%q
echo ISQL PART DONE %time%
call :fb dsb-s1
echo fb dsb-s1 done %time%
call :fb dsb-s2
echo fb dsb-s2 done %time%
call E:\fbdata\wc_restore.cmd
echo SQGDONE %time%
goto :eof

:one
echo %1 start %time%
%ISQLX% -i E:\fbdata\sqg\%1.sql > E:\results\sqg\%1.txt 2>&1
goto :eof

:fb
rem %1 = suite
del /q E:\results\sqg_fb_%1.csv E:\results\sqg_fb_%1.log 2>nul
for %%i in (1 2 3) do call :fbone %1
goto :eof

:fbone
%PY% -u E:\fbdata\tg_ab3.py --out E:\results\sqg_fb_%1.csv --expected E:\fbdata\exp_dsball_%1.json --db %W%/DSB_SF1_FB5.FDB --queries E:\bench\queries_hu --watchdog 120 --reps 3 >> E:\results\sqg_fb_%1.log 2>&1
sc query FB_impropt | findstr RUNNING >nul || (echo SERVER DOWN in %1 & sc start FB_impropt >nul & ping -n 12 127.0.0.1 >nul)
goto :eof
