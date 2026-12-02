@echo off
rem sqab.cmd - the queries of the full DSB run whose time changed without a change of the plan between the build
rem hedge2 (e60e2cea32, the run of the afternoon of 02.12.2026) and the build sqg (the cache of the sub-query
rem results, the run of the evening): the two builds one after another, three rounds, the order rotates,
rem the stand rests 40 seconds before every pass.
rem Results: E:\results\sqab_<build>_r<round>.csv. The settings of tpchgap8. Then f2 and the original config
rem are put back.
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=%LOCALAPPDATA%\Programs\Python\Python313\python.exe
set CONF=E:\fb50-impropt\firebird.conf
set DB=E:/fbdata/impropt_work/DSB_SF1_FB5.FDB
%PY% E:\fbdata\tg_mkconf8.py
if errorlevel 1 (echo CONF8 FAILED & goto :eof)
%PY% E:\fbdata\sqab_mkexp.py
if errorlevel 1 (echo MKEXP FAILED & goto :eof)
for %%b in (hedge2 sqg) do call :pass %%b 1
for %%b in (sqg hedge2) do call :pass %%b 2
for %%b in (hedge2 sqg) do call :pass %%b 3
call E:\fbdata\wc_restore.cmd
echo SQABDONE %time%
goto :eof

:pass
rem %1 = the engine file engine13_%1.dll, %2 = the round
sc stop FB_impropt >nul
ping -n 15 127.0.0.1 >nul
copy /y E:\fbdata\engine13_%1.dll E:\fb50-impropt\plugins\engine13.dll >nul
copy /y E:\fbdata\firebird_tg_par.conf %CONF% >nul
sc start FB_impropt >nul
ping -n 41 127.0.0.1 >nul
del /q E:\results\sqab_%1_r%2.csv E:\results\sqab_%1_r%2.log 2>nul
%PY% -u E:\fbdata\tg_ab3.py --out E:\results\sqab_%1_r%2.csv --expected E:\fbdata\exp_sqab.json --db %DB% --queries E:\bench\queries_hu --watchdog 120 --reps 3 >> E:\results\sqab_%1_r%2.log 2>&1
echo %1 r%2 done %time%
goto :eof
