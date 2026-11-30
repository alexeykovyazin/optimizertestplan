@echo off
rem ljscan.cmd - the plans of every query of the suites on two builds of v5.0-impr-opt:
rem ljb = f8e4e0ec2a (before the left join lift, note 4.76), ljf = 3f50c8c21c (the tip with the fixes of
rem pull request 89). Output: E:\results\ljall_b.csv (ljb), E:\results\ljall_l.csv (ljf).
rem Then f2 and the original config are put back.
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=%LOCALAPPDATA%\Programs\Python\Python313\python.exe
set CONF=E:\fb50-impropt\firebird.conf
%PY% E:\fbdata\tg_mkconf8.py
if errorlevel 1 (echo CONF8 FAILED & goto :eof)
call :swap engine13_ljb.dll firebird_tg_par.conf
%PY% -u E:\fbdata\plan_scan.py b all ljall
call :swap engine13_ljf.dll firebird_tg_par.conf
%PY% -u E:\fbdata\plan_scan.py l all ljall
call E:\fbdata\wc_restore.cmd
echo LJSCANDONE
goto :eof

:swap
sc stop FB_impropt >nul
ping -n 15 127.0.0.1 >nul
copy /y E:\fbdata\%1 E:\fb50-impropt\plugins\engine13.dll >nul
copy /y E:\fbdata\%2 %CONF% >nul
sc start FB_impropt >nul
ping -n 8 127.0.0.1 >nul
goto :eof
