@echo off
rem ljctl.cmd - the control passes of the TPC-H run of 30.11.2026 and the plan scan.
rem 1. The 19 fast TPC-H queries on lt3 (the build of 27.11.2026: 69407954b9 merged with pull request 83) and
rem    again on ljf (3f50c8c21c): the stand was restarted just before the first run, the control pass shows
rem    what the stand gives today for a build measured before. Results: E:\results\tpchfull_lt3c_fast.csv,
rem    E:\results\tpchfull_ljf2_fast.csv.
rem 2. The plans of every query of the suites on ljb (f8e4e0ec2a, before the left join lift) and on ljf:
rem    E:\results\ljall_main_b.csv, ljall_main_l.csv (the config of the TPC-H runs) and
rem    E:\results\ljall_horses_b.csv, ljall_horses_l.csv (the config of the suite horses-fdb with the new name of
rem    its parameter ExtStatisticsConstraints: UseIntegrityConstraints).
rem The settings of tpchgap8. Then f2 and the original config are put back.
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=%LOCALAPPDATA%\Programs\Python\Python313\python.exe
set CONF=E:\fb50-impropt\firebird.conf
set DB=E:/fbdata/impropt_work/TPCH_SF1_FB5.FDB
%PY% E:\fbdata\tg_mkconf8.py
if errorlevel 1 (echo CONF8 FAILED & goto :eof)
copy /y E:\fbdata\firebird_horses.conf E:\fbdata\firebird_horses_ic.conf >nul
echo.>> E:\fbdata\firebird_horses_ic.conf
echo UseIntegrityConstraints = true>> E:\fbdata\firebird_horses_ic.conf
call :build lt3 lt3c
call :build ljf ljf2
call :swap engine13_ljb.dll firebird_tg_par.conf
%PY% -u E:\fbdata\lj_scan.py b main ljall
call :swap engine13_ljb.dll firebird_horses_ic.conf
%PY% -u E:\fbdata\lj_scan.py b horses ljall
call :swap engine13_ljf.dll firebird_tg_par.conf
%PY% -u E:\fbdata\lj_scan.py l main ljall
call :swap engine13_ljf.dll firebird_horses_ic.conf
%PY% -u E:\fbdata\lj_scan.py l horses ljall
call E:\fbdata\wc_restore.cmd
echo LJCTLDONE
goto :eof

:build
rem %1 = the engine file engine13_%1.dll, %2 = the tag of the results
call :swap engine13_%1.dll firebird_tg_par.conf
del /q E:\results\tpchfull_%2_fast.csv E:\results\tpchfull_%2_fast.log 2>nul
for %%i in (1 2) do call :one %2
echo fb %2 done %time%
goto :eof

:one
%PY% -u E:\fbdata\tg_ab3.py --out E:\results\tpchfull_%1_fast.csv --expected E:\fbdata\exp_tg_fast.json --db %DB% --queries E:\bench\queries_hu --watchdog 180 --reps 3 >> E:\results\tpchfull_%1_fast.log 2>&1
sc query FB_impropt | findstr RUNNING >nul || (echo SERVER DOWN in %1 & sc start FB_impropt >nul & ping -n 12 127.0.0.1 >nul)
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
