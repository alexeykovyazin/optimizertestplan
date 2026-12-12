@echo off
rem rvy2.cmd - ten DSB SF1 queries whose plan changes under the new switches, one build under four settings:
rem   off = the settings of tpchgap8 (SubQueryConversion = true);
rem   te  = off + TableExpressionJoinByCost = true (the notes 4.102 and 4.103);
rem   sj  = off + SpecialJoinOrderByCost = true (the note 4.104);
rem   all = off + both.
rem The build: engine13_g2.dll, the tip of v5.0-impr-opt of 12.12.2026 with the fixes of the review.
rem Three rounds, the order of the settings rotates, the stand rests 40 seconds before every pass.
rem A pass: 1 warm-up and 3 measured runs of every query, the limit 180 s.
rem Results: E:\results\rvy2_<setting>_r<round>_<suite>.csv. Then f2 and the original config are put back.
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=%LOCALAPPDATA%\Programs\Python\Python313\python.exe
set CONF=E:\fb50-impropt\firebird.conf
set DB=E:/fbdata/impropt_work/DSB_SF1_FB5.FDB
%PY% E:\fbdata\tg_mkconf8.py
if errorlevel 1 (echo CONF8 FAILED & goto :eof)
%PY% E:\fbdata\rvy_mkconf.py
if errorlevel 1 (echo MKCONF FAILED & goto :eof)
%PY% E:\fbdata\rvy2_mkexp.py
if errorlevel 1 (echo MKEXP FAILED & goto :eof)
for %%c in (off te sj all) do call :pass %%c 1
for %%c in (all sj te off) do call :pass %%c 2
for %%c in (te off all sj) do call :pass %%c 3
call E:\fbdata\wc_restore.cmd
echo RVY2DONE %time%
goto :eof

:pass
rem %1 = the setting: the config is firebird_rvy_%1.conf, %2 = the round
sc stop FB_impropt >nul
ping -n 15 127.0.0.1 >nul
copy /y E:\fbdata\engine13_g2.dll E:\fb50-impropt\plugins\engine13.dll >nul
copy /y E:\fbdata\firebird_rvy_%1.conf %CONF% >nul
sc start FB_impropt >nul
fc /b E:\fbdata\engine13_g2.dll E:\fb50-impropt\plugins\engine13.dll >nul && echo swapped to g2 %1 %time%
ping -n 41 127.0.0.1 >nul
for %%s in (dsb-s1 dsb-s2) do call :one %1 %2 %%s
echo %1 r%2 done %time%
goto :eof

:one
rem %1 = the setting, %2 = the round, %3 = the suite
del /q E:\results\rvy2_%1_r%2_%3.csv E:\results\rvy2_%1_r%2_%3.log 2>nul
%PY% -u E:\fbdata\tg_ab3.py --out E:\results\rvy2_%1_r%2_%3.csv --expected E:\fbdata\exp_rvy2_%3.json --db %DB% --queries E:\bench\queries_hu --watchdog 180 --reps 3 >> E:\results\rvy2_%1_r%2_%3.log 2>&1
sc query FB_impropt | findstr RUNNING >nul || (echo SERVER DOWN in %1 r%2 %3 & sc start FB_impropt >nul & ping -n 12 127.0.0.1 >nul)
goto :eof
