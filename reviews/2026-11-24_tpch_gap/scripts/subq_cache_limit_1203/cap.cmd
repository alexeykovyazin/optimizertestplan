@echo off
rem cap.cmd - the check of the 16 MB limit of the grouped pass of a sub-query (the optimizer note 4.83) on
rem TPC-H SF1 Q17 and Q20.
rem 1. The build of the note 4.86 (engine13_ujp.dll, the limit of 16 MB): Q17 where the sub-query has
rem    "l_partkey <= N" for N = 160, 172 and 190 thousand, so the grouped pass gives N groups.
rem    E:\results\cap_ujp_v17_<N>.txt
rem 2. The same code with the limit of 1 GB for the grouped pass (engine13_cap.dll, an experiment): Q17 and Q20 as
rem    they are, and the same queries written as a join with a derived table with GROUP BY.
rem    E:\results\cap_cap_<query>.txt
rem 3. The same build: the queries 17, 20 and 22 through the runner (one run, the limit 300 s), the check of the
rem    results against exp_tg_slow.json. E:\results\cap_tpch_slow.csv
rem Every isql script prints the plan, the records read per table and the peak of the memory of the attachment.
rem NOTE: in the run of 03.12.2026 this file had LF line ends, cmd did not find the label "swap" at the first call
rem and the part 1 ran on the default engine. Its results are not used; cap2.cmd repeats the part 1.
rem The settings of tpchgap8. After the run f2 and the original config are put back.
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=%LOCALAPPDATA%\Programs\Python\Python313\python.exe
set CONF=E:\fb50-impropt\firebird.conf
set W=E:/fbdata/impropt_work
for /f "delims=" %%l in ('findstr /b /c:"set ISQL=" E:\fbdata\s036.cmd') do %%l
set ISQL=%ISQL:imdb_fb5.fdb=TPCH_SF1_FB5.FDB%
%PY% E:\fbdata\tg_mkconf8.py
if errorlevel 1 (echo CONF8 FAILED & goto :eof)
call :swap ujp 41
for %%q in (v17_160 v17_172 v17_190) do call :one ujp %%q
call :swap cap 41
for %%q in (q17 rw17 q20 rw20 q17 q20) do call :one cap %%q
del /q E:\results\cap_tpch_slow.csv E:\results\cap_tpch_slow.log 2>nul
%PY% -u E:\fbdata\tg_ab3.py --out E:\results\cap_tpch_slow.csv --expected E:\fbdata\exp_tg_slow.json --db %W%/TPCH_SF1_FB5.FDB --queries E:\bench\queries_hu --watchdog 300 --reps 1 >> E:\results\cap_tpch_slow.log 2>&1
echo runner done %time%
call E:\fbdata\wc_restore.cmd
echo CAPDONE %time%
goto :eof

:swap
rem %1 = the engine file engine13_%1.dll, %2 = the rest before the pass, seconds + 1
sc stop FB_impropt >nul
ping -n 15 127.0.0.1 >nul
copy /y E:\fbdata\engine13_%1.dll E:\fb50-impropt\plugins\engine13.dll >nul
copy /y E:\fbdata\firebird_tg_par.conf %CONF% >nul
sc start FB_impropt >nul
ping -n %2 127.0.0.1 >nul
goto :eof

:one
rem %1 = the build, %2 = the script cap_%2.sql; the output of a repeated script is added to the same file
echo ==== %1 %2 %time% >> E:\results\cap_%1_%2.txt
%ISQL% -i E:\fbdata\cap_%2.sql >> E:\results\cap_%1_%2.txt 2>&1
echo %1 %2 done %time%
goto :eof
