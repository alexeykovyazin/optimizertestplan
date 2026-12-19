@echo off
rem sprd.cmd - stand job of the data page copy on DSB SF1 (suites dsb-s1 and dsb-s2, 465 queries).
rem Build spr0 = page copy off, build spr4 = page copy on (full scans, index reads, legacy READ COMMITTED).
rem Config firebird_rvy_all.conf, 3 rounds, the order of the builds changes every round;
rem every pass: 1 warm-up run and 1 measured run of every query, the limit of one run is 60 s.
rem Runner tg_ab4.py (statistics from a fbtracemgr trace session). Results: E:\results\sprd_<build>_<suite>_r<round>.csv.
rem At the end the engine f2 and the original config are put back.
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=%LOCALAPPDATA%\Programs\Python\Python313\python.exe
set CONF=E:\fb50-impropt\firebird.conf
echo start %date% %time%
del /q E:\fbdata\SPRD.done 2>nul
call :pass spr0 1
call :pass spr4 1
call :pass spr4 2
call :pass spr0 2
call :pass spr0 3
call :pass spr4 3
call E:\fbdata\wc_restore.cmd
echo SPRDDONE %date% %time%
echo done > E:\fbdata\SPRD.done
goto :eof

:swap
sc stop FB_impropt >nul
ping -n 15 127.0.0.1 >nul
copy /y E:\fbdata\engine13_%1.dll E:\fb50-impropt\plugins\engine13.dll >nul
copy /y E:\fbdata\firebird_rvy_all.conf %CONF% >nul
sc start FB_impropt >nul
fc /b E:\fbdata\engine13_%1.dll E:\fb50-impropt\plugins\engine13.dll >nul && echo swapped to %1 round %2 %time%
ping -n 21 127.0.0.1 >nul
goto :eof

:pass
rem %1 = build, %2 = round
call :swap %1 %2
for %%s in (dsb-s1 dsb-s2) do (
del /q E:\results\sprd_%1_%%s_r%2.csv E:\results\sprd_%1_%%s_r%2.log 2>nul
%PY% -u E:\fbdata\tg_ab4.py --out E:\results\sprd_%1_%%s_r%2.csv --expected E:\fbdata\exp_dsball_%%s.json --db E:/fbdata/impropt_work/DSB_SF1_FB5.FDB --queries E:\bench\queries_hu --watchdog 60 --warmup 1 --reps 1 >> E:\results\sprd_%1_%%s_r%2.log 2>&1
sc query FB_impropt | findstr RUNNING >nul || (echo SERVER DOWN in %1 %%s round %2 & sc start FB_impropt >nul & ping -n 12 127.0.0.1 >nul)
echo %1 %%s round %2 done %time%
)
goto :eof
