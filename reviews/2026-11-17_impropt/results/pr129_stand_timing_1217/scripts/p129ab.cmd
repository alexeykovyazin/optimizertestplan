@echo off
rem p129ab.cmd - A/B of PR 129 (69b13848ff) against its base v5.0-impr-opt bc68e5a9df (build r15d).
rem Part 1, SQLStorm (embedded roots in E:\sqlstorm\ab6, alias ss with SubQueryConversion, TableExpressionJoinByCost,
rem   SpecialJoinOrderByCost): plans of all 18 251 queries on both builds, then the changed plans, 9660.sql and
rem   300 control queries, 3 rounds, limit 60 s, the order of the roots changes every 6 queries.
rem Part 2, catalogs on FB_impropt (config firebird_rvy_all.conf): every suite on both builds, the order of the builds
rem   changes from suite to suite, 1 warm-up run for the suites up to 250 queries, 1 measured run, limit 60 s.
rem At the end the engine f2 and the original config are put back.
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=%LOCALAPPDATA%\Programs\Python\Python313\python.exe
set CONF=E:\fb50-impropt\firebird.conf
set AB=E:\sqlstorm\ab6
echo start %date% %time%
del /q E:\fbdata\P129.done 2>nul
rem ---- part 1: SQLStorm
for %%r in (pb15_x pp129_x) do if exist %AB%\%%r rmdir /s /q %AB%\%%r
xcopy /e /i /q %AB%\s6s_x %AB%\pb15_x >nul
xcopy /e /i /q %AB%\s6s_x %AB%\pp129_x >nul
copy /y E:\fbdata\engine13_r15d.dll %AB%\pb15_x\plugins\engine13.dll >nul
copy /y E:\fbdata\engine13_p129.dll %AB%\pp129_x\plugins\engine13.dll >nul
copy /y E:\fbdata\p129_ss_databases.conf %AB%\pb15_x\databases.conf >nul
copy /y E:\fbdata\p129_ss_databases.conf %AB%\pp129_x\databases.conf >nul
fc /b E:\fbdata\engine13_r15d.dll %AB%\pb15_x\plugins\engine13.dll >nul && echo root pb15_x has r15d
fc /b E:\fbdata\engine13_p129.dll %AB%\pp129_x\plugins\engine13.dll >nul && echo root pp129_x has p129
cd /d %AB%
%PY% plans_all.py %AB%\pb15_x %AB%\p129_plans_pb15_x.jsonl
%PY% plans_all.py %AB%\pp129_x %AB%\p129_plans_pp129_x.jsonl
%PY% E:\fbdata\p129_sslist.py %AB%\p129_plans_pb15_x.jsonl %AB%\p129_plans_pp129_x.jsonl %AB%\p129_list.txt
set AB_ROOTS=pb15_x,pp129_x
set AB_LIST=p129_list.txt
set TQ_TIMEOUT=60
%PY% ab6_stand2.py 3 99999 p129
echo SQLStorm done %date% %time%
rem ---- part 2: catalogs
%PY% E:\fbdata\p129_mkexp.py
set N=0
call :suite tpch E:\bench\queries_hu E:/fbdata/impropt_work/TPCH_SF1_FB5.FDB 1
call :suite jcch-norm E:\bench\queries_hu E:/fbdata/impropt_work/JCCH_SF1_FB5.FDB 1
call :suite jcch-skew E:\bench\queries_hu E:/fbdata/impropt_work/JCCH_SF1_FB5.FDB 1
call :suite dsb-s1 E:\bench\queries_hu E:/fbdata/impropt_work/DSB_SF1_FB5.FDB 1
call :suite dsb-s2 E:\bench\queries_hu E:/fbdata/impropt_work/DSB_SF1_FB5.FDB 1
call :suite job E:\bench\queries E:/fbdata/impropt_work/imdb_xs.fdb 1
call :suite job-light E:\bench\queries E:/fbdata/impropt_work/imdb_xs.fdb 1
call :suite job-complex E:\bench\queries E:/fbdata/impropt_work/imdb_xs.fdb 1
call :suite ceb-imdb-regen E:\bench\queries E:/fbdata/impropt_work/imdb_xs.fdb 1
call :suite scale E:\bench\queries E:/fbdata/impropt_work/imdb_xs.fdb 0
call :suite synthetic E:\bench\queries E:/fbdata/impropt_work/imdb_xs.fdb 0
call :suite stats-ceb E:\bench\queries E:/fbdata/work/stats_pk_fk.fdb 1
call :suite stats-ceb-single E:\bench\queries E:/fbdata/work/stats_pk_fk.fdb 0
call :suite stats-ceb-subplans E:\bench\queries E:/fbdata/work/stats_pk_fk.fdb 0
call E:\fbdata\wc_restore.cmd
echo P129DONE %date% %time%
echo done > E:\fbdata\P129.done
goto :eof

:suite
rem %1 = suite, %2 = query folder, %3 = database, %4 = warm-up runs; the order of the builds changes every suite
set /a N=N+1
set /a ODD=N %% 2
if %ODD%==1 (call :pass r15d %1 %2 %3 %4 & call :pass p129 %1 %2 %3 %4) else (call :pass p129 %1 %2 %3 %4 & call :pass r15d %1 %2 %3 %4)
goto :eof

:pass
rem %1 = build, %2 = suite, %3 = query folder, %4 = database, %5 = warm-up runs
sc stop FB_impropt >nul
ping -n 15 127.0.0.1 >nul
copy /y E:\fbdata\engine13_%1.dll E:\fb50-impropt\plugins\engine13.dll >nul
copy /y E:\fbdata\firebird_rvy_all.conf %CONF% >nul
sc start FB_impropt >nul
fc /b E:\fbdata\engine13_%1.dll E:\fb50-impropt\plugins\engine13.dll >nul && echo swapped to %1 for %2 %time%
ping -n 21 127.0.0.1 >nul
del /q E:\results\p129_%1_%2.csv E:\results\p129_%1_%2.log 2>nul
%PY% -u E:\fbdata\tg_ab3.py --out E:\results\p129_%1_%2.csv --expected E:\fbdata\exp_p129_%2.json --db %4 --queries %3 --watchdog 60 --warmup %5 --reps 1 >> E:\results\p129_%1_%2.log 2>&1
sc query FB_impropt | findstr RUNNING >nul || (echo SERVER DOWN in %1 %2 & sc start FB_impropt >nul & ping -n 12 127.0.0.1 >nul)
echo %1 %2 done %time%
goto :eof
