@echo off
rem spr4.cmd - stand job of the data page copy, phase 2 and READ COMMITTED without READ CONSISTENCY.
rem Part 1, TPC-H A/B: build spr1 = phase 1 (commit 9b57ee8e64, full scans only),
rem   build spr4 = phase 1 + index reads + legacy READ COMMITTED. Config firebird_rvy_all.conf, 3 rounds,
rem   the order of the builds changes every round; every pass: 1 warm-up run, 1 measured run.
rem Part 2, several readers of one table: build spr0 = page copy off, build spr4. 2 rounds, script mr.py.
rem At the end the engine f2 and the original config are put back.
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=python.exe
set CONF=E:\fb50-impropt\firebird.conf
echo start %date% %time%
del /q E:\fbdata\SPR4.done 2>nul
call :pass spr1 all 1
call :pass spr4 all 1
call :pass spr4 all 2
call :pass spr1 all 2
call :pass spr1 all 3
call :pass spr4 all 3
call :readers spr0 all 1
call :readers spr4 all 1
call :readers spr4 all 2
call :readers spr0 all 2
call E:\fbdata\wc_restore.cmd
echo SPR4DONE %date% %time%
echo done > E:\fbdata\SPR4.done
goto :eof

:swap
sc stop FB_impropt >nul
ping -n 15 127.0.0.1 >nul
copy /y E:\fbdata\engine13_%1.dll E:\fb50-impropt\plugins\engine13.dll >nul
copy /y E:\fbdata\firebird_rvy_%2.conf %CONF% >nul
sc start FB_impropt >nul
fc /b E:\fbdata\engine13_%1.dll E:\fb50-impropt\plugins\engine13.dll >nul && echo swapped to %1 %2 round %3 %time%
ping -n 21 127.0.0.1 >nul
goto :eof

:pass
rem %1 = build, %2 = config tag, %3 = round
call :swap %1 %2 %3
for %%l in (fast slow) do (
del /q E:\results\spr4_%1_%2_%%l_r%3.csv E:\results\spr4_%1_%2_%%l_r%3.log 2>nul
%PY% -u E:\fbdata\tg_ab4.py --out E:\results\spr4_%1_%2_%%l_r%3.csv --expected E:\fbdata\exp_tg_%%l.json --db E:/fbdata/impropt_work/TPCH_SF1_FB5.FDB --queries E:\bench\queries_hu --watchdog 300 --warmup 1 --reps 1 >> E:\results\spr4_%1_%2_%%l_r%3.log 2>&1
)
sc query FB_impropt | findstr RUNNING >nul || (echo SERVER DOWN in %1 %2 %3 & sc start FB_impropt >nul & ping -n 12 127.0.0.1 >nul)
echo %1 %2 round %3 done %time%
goto :eof

:readers
call :swap %1 %2 %3
del /q E:\results\spr4_mr_%1_r%3.csv E:\results\spr4_mr_%1_r%3.log 2>nul
%PY% -u E:\fbdata\mr.py E:\results\spr4_mr_%1_r%3.csv %1 %3 >> E:\results\spr4_mr_%1_r%3.log 2>&1
sc query FB_impropt | findstr RUNNING >nul || (echo SERVER DOWN in readers %1 %3 & sc start FB_impropt >nul & ping -n 12 127.0.0.1 >nul)
echo readers %1 round %3 done %time%
goto :eof
