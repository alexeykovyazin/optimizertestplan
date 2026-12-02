@echo off
rem dsbx2.cmd - the hand-rewritten variants of the lagging DSB queries (x*.sql) and the original queries
rem (o*.sql) under the settings of the full DSB run of 02.12.2026: the build hedge2 (e60e2cea32) and the config
rem of tpchgap8 (DefaultDbCachePages = 128K, UseFileSystemCache = true, SubQueryConversion = true).
rem Every file runs its query twice in one isql session, the second run is the measurement.
rem After the run f2 and the original config are put back.
set PY=%LOCALAPPDATA%\Programs\Python\Python313\python.exe
set CONF=E:\fb50-impropt\firebird.conf
for /f "delims=" %%l in ('findstr /b /c:"set ISQL=" E:\fbdata\s036.cmd') do %%l
set ISQLX=%ISQL:imdb_fb5.fdb=DSB_SF1_FB5.FDB%
%PY% E:\fbdata\tg_mkconf8.py
if errorlevel 1 (echo CONF8 FAILED & goto :eof)
sc stop FB_impropt >nul
ping -n 20 127.0.0.1 >nul
copy /y E:\fbdata\engine13_hedge2.dll E:\fb50-impropt\plugins\engine13.dll >nul
copy /y E:\fbdata\firebird_tg_par.conf %CONF% >nul
sc start FB_impropt >nul
ping -n 8 127.0.0.1 >nul
rmdir /s /q E:\results\dsbx 2>nul
mkdir E:\results\dsbx
for %%q in (o054_05 o094_02 x054_05 x094_02 x001_05 x081_02 x032_05) do call :one %%q
call E:\fbdata\wc_restore.cmd
echo DSBXDONE %time%
goto :eof

:one
echo %1 start %time%
%ISQLX% -i E:\fbdata\dsbx\%1.sql > E:\results\dsbx\%1.txt 2>&1
goto :eof
