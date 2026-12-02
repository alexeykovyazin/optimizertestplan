@echo off
rem hedge2.cmd - the second check of the hash edges (note 4.80): the build with the tighter bridge rule
rem (engine13_hedge2.dll, commit e60e2cea32 of the branch v5.0-impr-opt-hash-edge).
rem 1. The plans of every query of the suites with JoinOrderHashEdges off (tag b) and on (tag l):
rem    E:\results\heall2_main_b.csv, heall2_main_l.csv, heall2_horses_b.csv, heall2_horses_l.csv.
rem 2. The queries picked by the first job (hedge.cmd: DSB 072 and DSB 084 spj) are timed with the setting on:
rem    E:\results\he_on3_<suite>.csv.
rem The settings of tpchgap8. Then f2 and the original config are put back.
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=%LOCALAPPDATA%\Programs\Python\Python313\python.exe
set CONF=E:\fb50-impropt\firebird.conf
set W=E:/fbdata/impropt_work
%PY% E:\fbdata\tg_mkconf8.py
if errorlevel 1 (echo CONF8 FAILED & goto :eof)
copy /y E:\fbdata\firebird_tg_par.conf E:\fbdata\firebird_tg_par_he0.conf >nul
echo.>> E:\fbdata\firebird_tg_par_he0.conf
echo JoinOrderHashEdges = false>> E:\fbdata\firebird_tg_par_he0.conf
copy /y E:\fbdata\firebird_horses.conf E:\fbdata\firebird_horses_ic.conf >nul
echo.>> E:\fbdata\firebird_horses_ic.conf
echo UseIntegrityConstraints = true>> E:\fbdata\firebird_horses_ic.conf
copy /y E:\fbdata\firebird_horses_ic.conf E:\fbdata\firebird_horses_ic_he0.conf >nul
echo JoinOrderHashEdges = false>> E:\fbdata\firebird_horses_ic_he0.conf

call :swap firebird_tg_par_he0.conf
%PY% -u E:\fbdata\lj_scan.py b main heall2
call :swap firebird_horses_ic_he0.conf
%PY% -u E:\fbdata\lj_scan.py b horses heall2
call :swap firebird_horses_ic.conf
%PY% -u E:\fbdata\lj_scan.py l horses heall2
call :swap firebird_tg_par.conf
%PY% -u E:\fbdata\lj_scan.py l main heall2
echo scan done %time%
call :fb on3 dsb-s1 %W%/DSB_SF1_FB5.FDB E:\bench\queries_hu
call :fb on3 dsb-s2 %W%/DSB_SF1_FB5.FDB E:\bench\queries_hu
call E:\fbdata\wc_restore.cmd
echo HEDGE2DONE %time%
goto :eof

:fb
rem %1 = pass, %2 = suite, %3 = database, %4 = the root of the queries
if not exist E:\fbdata\he_exp_%2.json goto :eof
del /q E:\results\he_%1_%2.csv E:\results\he_%1_%2.log 2>nul
for %%i in (1 2) do call :fbone %1 %2 %3 %4
goto :eof

:fbone
%PY% -u E:\fbdata\tg_ab3.py --out E:\results\he_%1_%2.csv --expected E:\fbdata\he_exp_%2.json --db %3 --queries %4 --watchdog 200 --reps 3 >> E:\results\he_%1_%2.log 2>&1
sc query FB_impropt | findstr RUNNING >nul || (echo SERVER DOWN in %1 %2 & sc start FB_impropt >nul & ping -n 12 127.0.0.1 >nul)
goto :eof

:swap
rem %1 = the config; the engine is always engine13_hedge2.dll
sc stop FB_impropt >nul
ping -n 15 127.0.0.1 >nul
copy /y E:\fbdata\engine13_hedge2.dll E:\fb50-impropt\plugins\engine13.dll >nul
copy /y E:\fbdata\%1 %CONF% >nul
sc start FB_impropt >nul
ping -n 8 127.0.0.1 >nul
goto :eof
