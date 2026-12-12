@echo off
rem rvy1.cmd - the plans of TPC-H, JCC-H, DSB and the IMDb suites on one build under four settings, nothing is
rem executed. The build: %RVYB% (engine13_%RVYB%.dll), the tip of v5.0-impr-opt of 12.12.2026.
rem   off = the settings of tpchgap8 (SubQueryConversion = true);
rem   te  = off + TableExpressionJoinByCost = true (the notes 4.102 and 4.103);
rem   sj  = off + SpecialJoinOrderByCost = true (the note 4.104);
rem   all = off + both.
rem Results: E:\results\rvy1_prep_<setting>.csv. Then f2 and the original config are put back.
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=%LOCALAPPDATA%\Programs\Python\Python313\python.exe
set CONF=E:\fb50-impropt\firebird.conf
set W=E:/fbdata/impropt_work
if "%RVYB%"=="" set RVYB=x0
%PY% E:\fbdata\tg_mkconf8.py
if errorlevel 1 (echo CONF8 FAILED & goto :eof)
%PY% E:\fbdata\rvy_mkconf.py
if errorlevel 1 (echo MKCONF FAILED & goto :eof)
for %%c in (off te sj all) do call :prep %%c
call E:\fbdata\wc_restore.cmd
echo RVY1DONE %time%
goto :eof

:prep
rem %1 = the setting: the config is firebird_rvy_%1.conf
sc stop FB_impropt >nul
ping -n 15 127.0.0.1 >nul
copy /y E:\fbdata\engine13_%RVYB%.dll E:\fb50-impropt\plugins\engine13.dll >nul
copy /y E:\fbdata\firebird_rvy_%1.conf %CONF% >nul
sc start FB_impropt >nul
fc /b E:\fbdata\engine13_%RVYB%.dll E:\fb50-impropt\plugins\engine13.dll >nul && echo swapped to %RVYB% %1 %time%
ping -n 8 127.0.0.1 >nul
del /q E:\results\rvy1_prep_%1.csv 2>nul
%PY% -u E:\fbdata\rv9d_prep2.py --out E:\results\rvy1_prep_%1.csv --db %W%/TPCH_SF1_FB5.FDB --queries E:\bench\queries_hu --suites tpch
%PY% -u E:\fbdata\rv9d_prep2.py --out E:\results\rvy1_prep_%1.csv --db %W%/JCCH_SF1_FB5.FDB --queries E:\bench\queries_hu --suites jcch-norm,jcch-skew
%PY% -u E:\fbdata\rv9d_prep2.py --out E:\results\rvy1_prep_%1.csv --db %W%/DSB_SF1_FB5.FDB --queries E:\bench\queries_hu --suites dsb-s1,dsb-s2
%PY% -u E:\fbdata\rv9d_prep2.py --out E:\results\rvy1_prep_%1.csv --db %W%/imdb_xs.fdb --queries E:\bench\queries --suites ceb-imdb-regen,job,job-light
echo %1 prep done %time%
goto :eof
