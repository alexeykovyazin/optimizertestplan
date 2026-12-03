@echo off
rem hes2.cmd - the full DSB run on the build hes (the optimizer note 4.85) once more: in the job hes.cmd the stand
rem ran about 1.8 times slower for 25 minutes (the second TPC-H round and the suite dsb-s1) on both builds.
rem The stand rests 2 minutes before the run. Suites dsb-s1 and dsb-s2, 465 queries: 1 warm-up and 3 measured
rem runs, the limit of one run is 120 s. E:\results\hes2_fb_<suite>.csv
rem The settings of tpchgap8. After the run f2 and the original config are put back.
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=%LOCALAPPDATA%\Programs\Python\Python313\python.exe
set CONF=E:\fb50-impropt\firebird.conf
set W=E:/fbdata/impropt_work
%PY% E:\fbdata\tg_mkconf8.py
if errorlevel 1 (echo CONF8 FAILED & goto :eof)
sc stop FB_impropt >nul
ping -n 15 127.0.0.1 >nul
copy /y E:\fbdata\engine13_hes.dll E:\fb50-impropt\plugins\engine13.dll >nul
copy /y E:\fbdata\firebird_tg_par.conf %CONF% >nul
sc start FB_impropt >nul
ping -n 121 127.0.0.1 >nul
call :fb dsb-s1
echo fb dsb-s1 done %time%
call :fb dsb-s2
echo fb dsb-s2 done %time%
call E:\fbdata\wc_restore.cmd
echo HES2DONE %time%
goto :eof

:fb
rem %1 = suite
del /q E:\results\hes2_fb_%1.csv E:\results\hes2_fb_%1.log 2>nul
for %%i in (1 2 3) do call :fbone %1
goto :eof

:fbone
%PY% -u E:\fbdata\tg_ab3.py --out E:\results\hes2_fb_%1.csv --expected E:\fbdata\exp_dsball_%1.json --db %W%/DSB_SF1_FB5.FDB --queries E:\bench\queries_hu --watchdog 120 --reps 3 >> E:\results\hes2_fb_%1.log 2>&1
sc query FB_impropt | findstr RUNNING >nul || (echo SERVER DOWN in %1 & sc start FB_impropt >nul & ping -n 12 127.0.0.1 >nul)
goto :eof
