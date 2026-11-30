@echo off
rem d72b.cmd - DSB 072 (variant 3): the check of the cause on the real data.
rem A temporary index on DATE_DIM (D_WEEK_SEQ) makes the second date table reachable from the sales in the
rem join order search. The query is run as written, then the index is dropped and its absence is checked.
rem Build ljf = 3f50c8c21c, the settings of tpchgap8. Output: E:\results\d72b.txt.
rem Then f2 and the original config are put back.
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=%LOCALAPPDATA%\Programs\Python\Python313\python.exe
set CONF=E:\fb50-impropt\firebird.conf
for /f "delims=" %%l in ('findstr /b /c:"set ISQL=" E:\fbdata\s036.cmd') do %%l
set ISQL=%ISQL:imdb_fb5.fdb=DSB_SF1_FB5.FDB%
%PY% E:\fbdata\tg_mkconf8.py
if errorlevel 1 (echo CONF8 FAILED & goto :eof)
sc stop FB_impropt >nul
ping -n 15 127.0.0.1 >nul
copy /y E:\fbdata\engine13_ljf.dll E:\fb50-impropt\plugins\engine13.dll >nul
copy /y E:\fbdata\firebird_tg_par.conf %CONF% >nul
sc start FB_impropt >nul
ping -n 8 127.0.0.1 >nul
%ISQL% -i E:\fbdata\d72b_1.sql > E:\results\d72b.txt 2>&1
echo index made %time%
%ISQL% -i E:\fbdata\d72b_2.sql >> E:\results\d72b.txt 2>&1
echo query done %time%
%ISQL% -i E:\fbdata\d72b_3.sql >> E:\results\d72b.txt 2>&1
echo index dropped %time%
call E:\fbdata\wc_restore.cmd
echo D72BDONE
