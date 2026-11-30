@echo off
rem tpchfull2.cmd - all 22 queries of TPC-H SF1 on the builds of the left join review (30.11.2026):
rem ljf = v5.0-impr-opt-leftjoin-review 3f50c8c21c (the tip with the fixes of pull request 89),
rem ljt = v5.0-impr-opt 80410e4b1a (the tip), ljfic = ljf with UseIntegrityConstraints = true.
rem The 19 queries of exp_tg_fast.json: 1 warm-up and 3 measured runs, two rounds, the limit 180 s.
rem The queries 17, 20 and 22 (exp_tg_slow.json): one run, the limit 300 s.
rem Results: E:\results\tpchfull_<tag>_fast.csv, E:\results\tpchfull_<tag>_slow.csv.
rem The settings of tpchgap8. Then f2 and the original config are put back.
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=%LOCALAPPDATA%\Programs\Python\Python313\python.exe
set CONF=E:\fb50-impropt\firebird.conf
set DB=E:/fbdata/impropt_work/TPCH_SF1_FB5.FDB
%PY% E:\fbdata\tg_mkconf8.py
if errorlevel 1 (echo CONF8 FAILED & goto :eof)
copy /y E:\fbdata\firebird_tg_par.conf E:\fbdata\firebird_tg_par_ic.conf >nul
echo.>> E:\fbdata\firebird_tg_par_ic.conf
echo UseIntegrityConstraints = true>> E:\fbdata\firebird_tg_par_ic.conf
call :build ljf ljf firebird_tg_par.conf
call :build ljt ljt firebird_tg_par.conf
call :build ljf ljfic firebird_tg_par_ic.conf
call E:\fbdata\wc_restore.cmd
echo TPCHFULL2DONE
goto :eof

:build
rem %1 = the engine file engine13_%1.dll, %2 = the tag of the results, %3 = the config
sc stop FB_impropt >nul
ping -n 15 127.0.0.1 >nul
copy /y E:\fbdata\engine13_%1.dll E:\fb50-impropt\plugins\engine13.dll >nul
copy /y E:\fbdata\%3 %CONF% >nul
sc start FB_impropt >nul
ping -n 8 127.0.0.1 >nul
del /q E:\results\tpchfull_%2_fast.csv E:\results\tpchfull_%2_fast.log E:\results\tpchfull_%2_slow.csv E:\results\tpchfull_%2_slow.log 2>nul
for %%i in (1 2) do call :one %2 fast 180 3
call :one %2 slow 300 1
echo fb %2 done %time%
goto :eof

:one
%PY% -u E:\fbdata\tg_ab3.py --out E:\results\tpchfull_%1_%2.csv --expected E:\fbdata\exp_tg_%2.json --db %DB% --queries E:\bench\queries_hu --watchdog %3 --reps %4 >> E:\results\tpchfull_%1_%2.log 2>&1
sc query FB_impropt | findstr RUNNING >nul || (echo SERVER DOWN in %1 %2 & sc start FB_impropt >nul & ping -n 12 127.0.0.1 >nul)
goto :eof
