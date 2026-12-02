@echo off
rem dsbpg2.cmd - the PostgreSQL part of the full DSB run of 02.12.2026 (see dsbfull.cmd), one process
rem (max_parallel_workers_per_gather = 0). It continues dsbpg.cmd, which was stopped in its round 1.
rem The templates 032, 081 and 092 take minutes per query on PostgreSQL (the limits of their files are 1800 s
rem and 300 s). So:
rem   - every other query: the warm-up round 0 was made by dsbpg.cmd; here three measured rounds,
rem     E:\results\dsbfull_pg\ser_r<N>\;
rem   - the templates 081 (both scales) and 032 (the second scale): one run, E:\results\dsbfull_pg\ser_slow\;
rem   - the template 032 of the first scale: the one run of the stopped warm-up round of dsbfull.cmd;
rem   - the template 092: the one run of the round 0 of dsbpg.cmd.
rem PGLOGIN (the job on the stand sets the PostgreSQL login here from a local file; the line is not in the repository)
set "LC_MESSAGES=C"
rem the queries a stopped psql left on the server
C:\pgsql\bin\psql.exe -U postgres -d postgres -A -t -q -c "select count(pg_terminate_backend(pid)) from pg_stat_activity where datname = 'dsb' and pid <> pg_backend_pid()"
ping -n 8 127.0.0.1 >nul
for %%r in (1 2 3) do rmdir /s /q E:\results\dsbfull_pg\ser_r%%r 2>nul
set PGOPTIONS=-c max_parallel_workers_per_gather=0
for %%r in (1 2 3) do call :pground %%r
mkdir E:\results\dsbfull_pg\ser_slow
for %%v in (01 02 03 04 05) do call :pgslow s1 q_dsb_081_%%v
echo pg slow s1 081 done %time%
for %%v in (01 02 03 04 05) do call :pgslow s2 q_dsb_081_%%v
echo pg slow s2 081 done %time%
for %%v in (01 02 03 04 05) do call :pgslow s2 q_dsb_032_%%v
echo pg slow s2 032 done %time%
set PGOPTIONS=
echo DSBPG2DONE %time%
goto :eof

:pground
rem %1 = round (0 is the warm-up)
mkdir E:\results\dsbfull_pg\ser_r%1
for %%f in (E:\pgdumps\dsb-s1ref\q_*.sql) do call :pgone %1 s1 %%~nf
for %%f in (E:\pgdumps\dsb-s2ref\q_*.sql) do call :pgone %1 s2 %%~nf
echo pg round %1 done %time%
goto :eof

:pgone
rem %1 = round, %2 = the scale of the parameters (s1 or s2), %3 = the name of the query file (q_<query>)
echo %3| findstr /c:"dsb_032_0" /c:"dsb_081_0" /c:"dsb_092_0" >nul && goto :eof
set QN=%3
C:\pgsql\bin\psql.exe -U postgres -d dsb -A -t -q -f E:\pgdumps\dsb-%2ref\%3.sql > E:\results\dsbfull_pg\ser_r%1\%2_%QN:~2%.csv 2> E:\results\dsbfull_pg\ser_r%1\%2_%QN:~2%.err
goto :eof

:pgslow
rem %1 = the scale of the parameters, %2 = the name of the query file
set QN=%2
C:\pgsql\bin\psql.exe -U postgres -d dsb -A -t -q -f E:\pgdumps\dsb-%1ref\%2.sql > E:\results\dsbfull_pg\ser_slow\%1_%QN:~2%.csv 2> E:\results\dsbfull_pg\ser_slow\%1_%QN:~2%.err
goto :eof
