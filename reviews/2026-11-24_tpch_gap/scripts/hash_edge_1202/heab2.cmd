@echo off
rem heab2.cmd - why the TPC-H query 1 is slower on the build hedge2 (02.12.2026): the code or the place of the
rem code in the file. Two queries (1 and 6 - a full scan of LINEITEM with no join), five builds, three rounds;
rem the order of the builds rotates, the stand rests 40 seconds before every pass.
rem base   = e911a720b0, the tip of v5.0-impr-opt before the hash edges;
rem tipb   = 93c7f83836, the merge of pull request 90 (the first variant of the hash edges);
rem hedge2 = e60e2cea32, the final code (pull request 91);
rem pad3, pad40 = the sources of hedge2 plus 3 or 40 statements that never run, in InnerJoin::getHashRelationships:
rem          the same code at other addresses.
rem Results: E:\results\heab2_<build>_r<round>.csv. The settings of tpchgap8. Then f2 and the original config
rem are put back.
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=%LOCALAPPDATA%\Programs\Python\Python313\python.exe
set CONF=E:\fb50-impropt\firebird.conf
set DB=E:/fbdata/impropt_work/TPCH_SF1_FB5.FDB
%PY% E:\fbdata\tg_mkconf8.py
if errorlevel 1 (echo CONF8 FAILED & goto :eof)
for %%b in (base tipb hedge2 pad3 pad40) do call :pass %%b 1
for %%b in (pad40 hedge2 base pad3 tipb) do call :pass %%b 2
for %%b in (hedge2 pad3 tipb pad40 base) do call :pass %%b 3
call E:\fbdata\wc_restore.cmd
echo HEAB2DONE %time%
goto :eof

:pass
rem %1 = the engine file engine13_%1.dll, %2 = the round
sc stop FB_impropt >nul
ping -n 15 127.0.0.1 >nul
copy /y E:\fbdata\engine13_%1.dll E:\fb50-impropt\plugins\engine13.dll >nul
copy /y E:\fbdata\firebird_tg_par.conf %CONF% >nul
sc start FB_impropt >nul
ping -n 41 127.0.0.1 >nul
del /q E:\results\heab2_%1_r%2.csv E:\results\heab2_%1_r%2.log 2>nul
%PY% -u E:\fbdata\tg_ab3.py --out E:\results\heab2_%1_r%2.csv --expected E:\fbdata\exp_heq1.json --db %DB% --queries E:\bench\queries_hu --watchdog 180 --reps 3 >> E:\results\heab2_%1_r%2.log 2>&1
echo %1 r%2 done %time%
goto :eof
