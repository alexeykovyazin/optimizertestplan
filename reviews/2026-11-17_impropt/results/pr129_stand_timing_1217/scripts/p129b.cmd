@echo off
rem p129b.cmd - the tail of p129ab.cmd after it was stopped in the suite synthetic (17.12.2026, 20:5x):
rem synthetic with its first 100 queries (exp_p129_synthetic.json, cut by p129_cut100.py), then the STATS suites.
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=%LOCALAPPDATA%\Programs\Python\Python313\python.exe
set CONF=E:\fb50-impropt\firebird.conf
set AB=E:\sqlstorm\ab6
set N=10
set /a N=N+1
set /a ODD=N %% 2
call :suite synthetic E:\bench\queries E:/fbdata/impropt_work/imdb_xs.fdb 0
call :suite stats-ceb E:\bench\queries E:/fbdata/work/stats_pk_fk.fdb 1
call :suite stats-ceb-single E:\bench\queries E:/fbdata/work/stats_pk_fk.fdb 0
call :suite stats-ceb-subplans E:\bench\queries E:/fbdata/work/stats_pk_fk.fdb 0
call E:\fbdata\wc_restore.cmd
echo P129DONE (p129b) %date% %time%
echo done > E:\fbdata\P129.done
goto :eof

:suite
rem %1 = suite, %2 = query folder, %3 = database, %4 = warm-up runs; the order of the builds changes every suite
set /a N=N+1
set /a ODD=N %% 2
if %ODD%==1 (call :pass r15d %1 %2 %3 %4 & call :pass p129 %1 %2 %3 %4) else (call :pass p129 %1 %2 %3 %4 & call :pass r15d %1 %2 %3 %4)
goto :eof

:pass
rem %1 = build, %2 = suite, %3 = query folder, %4 = database, %5 = warm-up runs
sc stop FB_impropt >nul
ping -n 15 127.0.0.1 >nul
copy /y E:\fbdata\engine13_%1.dll E:\fb50-impropt\plugins\engine13.dll >nul
copy /y E:\fbdata\firebird_rvy_all.conf %CONF% >nul
sc start FB_impropt >nul
fc /b E:\fbdata\engine13_%1.dll E:\fb50-impropt\plugins\engine13.dll >nul && echo swapped to %1 for %2 %time%
ping -n 21 127.0.0.1 >nul
del /q E:\results\p129_%1_%2.csv E:\results\p129_%1_%2.log 2>nul
%PY% -u E:\fbdata\tg_ab3.py --out E:\results\p129_%1_%2.csv --expected E:\fbdata\exp_p129_%2.json --db %4 --queries %3 --watchdog 60 --warmup %5 --reps 1 >> E:\results\p129_%1_%2.log 2>&1
sc query FB_impropt | findstr RUNNING >nul || (echo SERVER DOWN in %1 %2 & sc start FB_impropt >nul & ping -n 12 127.0.0.1 >nul)
echo %1 %2 done %time%
goto :eof
