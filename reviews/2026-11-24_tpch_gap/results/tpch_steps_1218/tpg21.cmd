@echo off
rem tpg21.cmd - TPC-H A/B: v5.0-impr-opt 6da31aba90 (build tp0) against perf/tpch-gap-1218 (build tp5),
rem config firebird_rvy_all.conf, 3 rounds, the order of the builds changes every round; then 3 rounds of
rem tp5 with JoinOrderDP = true. Every pass: 1 warm-up run, 1 measured run. At the end the engine f2 and the
rem original config are put back.
rem The runner tg_ab4.py starts a trace session with fbtracemgr and writes the execution statistics of every
rem measured run into the CSV: server time, page reads and fetches, record reads of every table.
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=python.exe
set CONF=E:\fb50-impropt\firebird.conf
echo start %date% %time%
del /q E:\fbdata\TPG21.done 2>nul
copy /y E:\fbdata\firebird_rvy_all.conf E:\fbdata\firebird_rvy_all_dp.conf >nul
echo JoinOrderDP = true>> E:\fbdata\firebird_rvy_all_dp.conf
call :pass tp0 all 1
call :pass tp5 all 1
call :pass tp5 all 2
call :pass tp0 all 2
call :pass tp0 all 3
call :pass tp5 all 3
call :pass tp5 all_dp 1
call :pass tp5 all_dp 2
call :pass tp5 all_dp 3
call E:\fbdata\wc_restore.cmd
echo TPG21DONE %date% %time%
echo done > E:\fbdata\TPG21.done
goto :eof

:pass
rem %1 = build, %2 = config tag, %3 = round
sc stop FB_impropt >nul
ping -n 15 127.0.0.1 >nul
copy /y E:\fbdata\engine13_%1.dll E:\fb50-impropt\plugins\engine13.dll >nul
copy /y E:\fbdata\firebird_rvy_%2.conf %CONF% >nul
sc start FB_impropt >nul
fc /b E:\fbdata\engine13_%1.dll E:\fb50-impropt\plugins\engine13.dll >nul && echo swapped to %1 %2 round %3 %time%
ping -n 21 127.0.0.1 >nul
for %%l in (fast slow) do (
del /q E:\results\tpg21_%1_%2_%%l_r%3.csv E:\results\tpg21_%1_%2_%%l_r%3.log 2>nul
%PY% -u E:\fbdata\tg_ab4.py --out E:\results\tpg21_%1_%2_%%l_r%3.csv --expected E:\fbdata\exp_tg_%%l.json --db E:/fbdata/impropt_work/TPCH_SF1_FB5.FDB --queries E:\bench\queries_hu --watchdog 300 --warmup 1 --reps 1 >> E:\results\tpg21_%1_%2_%%l_r%3.log 2>&1
)
sc query FB_impropt | findstr RUNNING >nul || (echo SERVER DOWN in %1 %2 %3 & sc start FB_impropt >nul & ping -n 12 127.0.0.1 >nul)
echo %1 %2 round %3 done %time%
goto :eof
