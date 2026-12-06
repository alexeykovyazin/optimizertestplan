@echo off
rem rv9d2.cmd - the plans of JCC-H (jcch-norm, jcch-skew) and of the IMDb suites (ceb-imdb-regen, job, job-light)
rem on three builds, nothing is executed:
rem   rv9p = 00060306b1, the build before the reviewed commits (pull request 103);
rem   rv9h = 2263654598, the tip of v5.0-impr-opt with the reviewed commits;
rem   rv9f = b9eb60f053, the tip with the fixes of pull request 105.
rem Results: E:\results\rv9d2_prep_<build>.csv. The settings of tpchgap8. Then f2 and the original config
rem are put back.
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=%LOCALAPPDATA%\Programs\Python\Python313\python.exe
set CONF=E:\fb50-impropt\firebird.conf
set W=E:/fbdata/impropt_work
%PY% E:\fbdata\tg_mkconf8.py
if errorlevel 1 (echo CONF8 FAILED & goto :eof)
for %%b in (rv9p rv9h rv9f) do call :prep %%b
call E:\fbdata\wc_restore.cmd
echo RV9D2DONE %time%
goto :eof

:prep
rem %1 = the build: the engine file is engine13_%1.dll
sc stop FB_impropt >nul
ping -n 15 127.0.0.1 >nul
copy /y E:\fbdata\engine13_%1.dll E:\fb50-impropt\plugins\engine13.dll >nul
copy /y E:\fbdata\firebird_tg_par.conf %CONF% >nul
sc start FB_impropt >nul
fc /b E:\fbdata\engine13_%1.dll E:\fb50-impropt\plugins\engine13.dll >nul && echo swapped to %1 %time%
ping -n 8 127.0.0.1 >nul
del /q E:\results\rv9d2_prep_%1.csv 2>nul
%PY% -u E:\fbdata\rv9d_prep2.py --out E:\results\rv9d2_prep_%1.csv --db %W%/JCCH_SF1_FB5.FDB --queries E:\bench\queries_hu --suites jcch-norm,jcch-skew
%PY% -u E:\fbdata\rv9d_prep2.py --out E:\results\rv9d2_prep_%1.csv --db %W%/imdb_xs.fdb --queries E:\bench\queries --suites ceb-imdb-regen,job,job-light
echo %1 prep done %time%
goto :eof
