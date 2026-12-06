@echo off
rem rv9.cmd - TPC-H SF1 on three builds one after another, to measure the fixes of the review of the notes
rem 4.95, 4.97 and 4.98 (pull request 105):
rem   rv9p = 00060306b1, the build before the reviewed commits (pull request 103);
rem   rv9h = 2263654598, the tip of v5.0-impr-opt with the reviewed commits;
rem   rv9f = b9eb60f053, the tip with the fixes of pull request 105.
rem Three rounds, the order rotates, the stand rests 40 seconds before every pass.
rem A pass: the 19 queries of exp_tg_fast.json and the query 22, 1 warm-up and 3 measured runs, the limit 180 s.
rem After the rounds: the queries 17 and 20 on every build, one run without a warm-up, the limit 300 s.
rem Results: E:\results\rv9_<build>_r<round>.csv, rv9_<build>_r<round>_q22.csv, rv9_<build>_slow.csv.
rem The settings of tpchgap8. Then f2 and the original config are put back.
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=%LOCALAPPDATA%\Programs\Python\Python313\python.exe
set CONF=E:\fb50-impropt\firebird.conf
set DB=E:/fbdata/impropt_work/TPCH_SF1_FB5.FDB
%PY% E:\fbdata\tg_mkconf8.py
if errorlevel 1 (echo CONF8 FAILED & goto :eof)
%PY% E:\fbdata\rv9_mkexp.py
if errorlevel 1 (echo MKEXP FAILED & goto :eof)
for %%b in (rv9p rv9h rv9f) do call :pass %%b 1
for %%b in (rv9f rv9p rv9h) do call :pass %%b 2
for %%b in (rv9h rv9f rv9p) do call :pass %%b 3
for %%b in (rv9h rv9f rv9p) do call :slow %%b
call E:\fbdata\wc_restore.cmd
echo RV9DONE %time%
goto :eof

:swap
rem %1 = the build: the engine file is engine13_%1.dll
sc stop FB_impropt >nul
ping -n 15 127.0.0.1 >nul
copy /y E:\fbdata\engine13_%1.dll E:\fb50-impropt\plugins\engine13.dll >nul
copy /y E:\fbdata\firebird_tg_par.conf %CONF% >nul
sc start FB_impropt >nul
fc /b E:\fbdata\engine13_%1.dll E:\fb50-impropt\plugins\engine13.dll >nul && echo swapped to %1 %time%
goto :eof

:pass
rem %1 = the build, %2 = the round
call :swap %1
ping -n 41 127.0.0.1 >nul
del /q E:\results\rv9_%1_r%2.csv E:\results\rv9_%1_r%2_q22.csv E:\results\rv9_%1_r%2.log 2>nul
%PY% -u E:\fbdata\tg_ab3.py --out E:\results\rv9_%1_r%2.csv --expected E:\fbdata\exp_tg_fast.json --db %DB% --queries E:\bench\queries_hu --watchdog 180 --reps 3 >> E:\results\rv9_%1_r%2.log 2>&1
sc query FB_impropt | findstr RUNNING >nul || (echo SERVER DOWN in %1 r%2 & sc start FB_impropt >nul & ping -n 12 127.0.0.1 >nul)
%PY% -u E:\fbdata\tg_ab3.py --out E:\results\rv9_%1_r%2_q22.csv --expected E:\fbdata\exp_rv9_q22.json --db %DB% --queries E:\bench\queries_hu --watchdog 180 --reps 3 >> E:\results\rv9_%1_r%2.log 2>&1
echo %1 r%2 done %time%
goto :eof

:slow
rem %1 = the build
call :swap %1
ping -n 41 127.0.0.1 >nul
del /q E:\results\rv9_%1_slow.csv E:\results\rv9_%1_slow.log 2>nul
%PY% -u E:\fbdata\tg_ab3.py --out E:\results\rv9_%1_slow.csv --expected E:\fbdata\exp_rv9_slow.json --db %DB% --queries E:\bench\queries_hu --watchdog 300 --warmup 0 --reps 1 >> E:\results\rv9_%1_slow.log 2>&1
sc query FB_impropt | findstr RUNNING >nul || (echo SERVER DOWN in %1 slow & sc start FB_impropt >nul & ping -n 12 127.0.0.1 >nul)
echo %1 slow done %time%
goto :eof
