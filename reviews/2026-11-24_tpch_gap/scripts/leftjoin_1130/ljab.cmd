@echo off
rem ljab.cmd - an alternating control of the TPC-H runs of 30.11.2026: five queries (1 and 6 - a full scan of
rem LINEITEM with no join; 3, 12 and 19 - joins) on four builds, four rounds. The order of the builds rotates
rem from round to round (every build takes every place once), and the stand rests 40 seconds before every
rem pass: the place of a pass in the job must not decide its time. The speed of one CPU core is measured
rem before and after every pass (cpu_probe.py).
rem lt3 = the build of 27.11.2026, ljb = f8e4e0ec2a (before the left join lift), ljt = 80410e4b1a (the tip),
rem ljf = 3f50c8c21c (the tip with the fixes of pull request 89).
rem Results: E:\results\ljab_<build>_r<round>.csv. The settings of tpchgap8. Then f2 and the original config
rem are put back.
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=%LOCALAPPDATA%\Programs\Python\Python313\python.exe
set CONF=E:\fb50-impropt\firebird.conf
set DB=E:/fbdata/impropt_work/TPCH_SF1_FB5.FDB
%PY% E:\fbdata\tg_mkconf8.py
if errorlevel 1 (echo CONF8 FAILED & goto :eof)
for %%b in (lt3 ljb ljt ljf) do call :pass %%b 1
for %%b in (ljf ljt ljb lt3) do call :pass %%b 2
for %%b in (ljb lt3 ljf ljt) do call :pass %%b 3
for %%b in (ljt ljf lt3 ljb) do call :pass %%b 4
call E:\fbdata\wc_restore.cmd
echo LJABDONE
goto :eof

:pass
rem %1 = the engine file engine13_%1.dll, %2 = the round
sc stop FB_impropt >nul
ping -n 15 127.0.0.1 >nul
copy /y E:\fbdata\engine13_%1.dll E:\fb50-impropt\plugins\engine13.dll >nul
copy /y E:\fbdata\firebird_tg_par.conf %CONF% >nul
sc start FB_impropt >nul
ping -n 41 127.0.0.1 >nul
%PY% E:\fbdata\cpu_probe.py before_%1_r%2
del /q E:\results\ljab_%1_r%2.csv E:\results\ljab_%1_r%2.log 2>nul
%PY% -u E:\fbdata\tg_ab3.py --out E:\results\ljab_%1_r%2.csv --expected E:\fbdata\exp_ljab.json --db %DB% --queries E:\bench\queries_hu --watchdog 180 --reps 3 >> E:\results\ljab_%1_r%2.log 2>&1
%PY% E:\fbdata\cpu_probe.py after_%1_r%2
echo %1 r%2 done %time%
goto :eof
