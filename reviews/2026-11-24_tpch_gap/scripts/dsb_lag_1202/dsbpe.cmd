@echo off
rem dsbpe.cmd - EXPLAIN (ANALYZE) of the DSB queries where Firebird is behind, PostgreSQL in one process.
set "LC_MESSAGES=C"
set PGOPTIONS=-c max_parallel_workers_per_gather=0
rmdir /s /q E:\results\dsbpe 2>nul
mkdir E:\results\dsbpe
C:\pgsql\bin\psql.exe -U postgres -d dsb -A -t -q -f E:\pgdumps\dsb-s1ref\pe_dsb_001_05.sql > E:\results\dsbpe\pe_dsb_001_05.json 2> E:\results\dsbpe\pe_dsb_001_05.err
C:\pgsql\bin\psql.exe -U postgres -d dsb -A -t -q -f E:\pgdumps\dsb-s1ref\pe_dsb_001_01.sql > E:\results\dsbpe\pe_dsb_001_01.json 2> E:\results\dsbpe\pe_dsb_001_01.err
C:\pgsql\bin\psql.exe -U postgres -d dsb -A -t -q -f E:\pgdumps\dsb-s1ref\pe_dsb_094_02.sql > E:\results\dsbpe\pe_dsb_094_02.json 2> E:\results\dsbpe\pe_dsb_094_02.err
C:\pgsql\bin\psql.exe -U postgres -d dsb -A -t -q -f E:\pgdumps\dsb-s1ref\pe_dsb_094_01.sql > E:\results\dsbpe\pe_dsb_094_01.json 2> E:\results\dsbpe\pe_dsb_094_01.err
C:\pgsql\bin\psql.exe -U postgres -d dsb -A -t -q -f E:\pgdumps\dsb-s1ref\pe_dsb_023_02.sql > E:\results\dsbpe\pe_dsb_023_02.json 2> E:\results\dsbpe\pe_dsb_023_02.err
C:\pgsql\bin\psql.exe -U postgres -d dsb -A -t -q -f E:\pgdumps\dsb-s1ref\pe_dsb_054_05.sql > E:\results\dsbpe\pe_dsb_054_05.json 2> E:\results\dsbpe\pe_dsb_054_05.err
C:\pgsql\bin\psql.exe -U postgres -d dsb -A -t -q -f E:\pgdumps\dsb-s1ref\pe_dsb_064_04.sql > E:\results\dsbpe\pe_dsb_064_04.json 2> E:\results\dsbpe\pe_dsb_064_04.err
C:\pgsql\bin\psql.exe -U postgres -d dsb -A -t -q -f E:\pgdumps\dsb-s1ref\pe_dsb_081_02.sql > E:\results\dsbpe\pe_dsb_081_02.json 2> E:\results\dsbpe\pe_dsb_081_02.err
C:\pgsql\bin\psql.exe -U postgres -d dsb -A -t -q -f E:\pgdumps\dsb-s1ref\pe_dsb_032_05.sql > E:\results\dsbpe\pe_dsb_032_05.json 2> E:\results\dsbpe\pe_dsb_032_05.err
C:\pgsql\bin\psql.exe -U postgres -d dsb -A -t -q -f E:\pgdumps\dsb-s1ref\pe_dsb_059_04.sql > E:\results\dsbpe\pe_dsb_059_04.json 2> E:\results\dsbpe\pe_dsb_059_04.err
C:\pgsql\bin\psql.exe -U postgres -d dsb -A -t -q -f E:\pgdumps\dsb-s1ref\pe_dsb_100_02.sql > E:\results\dsbpe\pe_dsb_100_02.json 2> E:\results\dsbpe\pe_dsb_100_02.err
C:\pgsql\bin\psql.exe -U postgres -d dsb -A -t -q -f E:\pgdumps\dsb-s1ref\pe_dsb_084_01.sql > E:\results\dsbpe\pe_dsb_084_01.json 2> E:\results\dsbpe\pe_dsb_084_01.err
C:\pgsql\bin\psql.exe -U postgres -d dsb -A -t -q -f E:\pgdumps\dsb-s1ref\pe_dsb_058_04.sql > E:\results\dsbpe\pe_dsb_058_04.json 2> E:\results\dsbpe\pe_dsb_058_04.err
C:\pgsql\bin\psql.exe -U postgres -d dsb -A -t -q -f E:\pgdumps\dsb-s1ref\pe_dsb_050_01.sql > E:\results\dsbpe\pe_dsb_050_01.json 2> E:\results\dsbpe\pe_dsb_050_01.err
C:\pgsql\bin\psql.exe -U postgres -d dsb -A -t -q -f E:\pgdumps\dsb-s1ref\pe_dsb_027_spj_02.sql > E:\results\dsbpe\pe_dsb_027_spj_02.json 2> E:\results\dsbpe\pe_dsb_027_spj_02.err
C:\pgsql\bin\psql.exe -U postgres -d dsb -A -t -q -f E:\pgdumps\dsb-s1ref\pe_dsb_085_04.sql > E:\results\dsbpe\pe_dsb_085_04.json 2> E:\results\dsbpe\pe_dsb_085_04.err
C:\pgsql\bin\psql.exe -U postgres -d dsb -A -t -q -f E:\pgdumps\dsb-s1ref\pe_dsb_013_04.sql > E:\results\dsbpe\pe_dsb_013_04.json 2> E:\results\dsbpe\pe_dsb_013_04.err
C:\pgsql\bin\psql.exe -U postgres -d dsb -A -t -q -f E:\pgdumps\dsb-s1ref\pe_dsb_075_01.sql > E:\results\dsbpe\pe_dsb_075_01.json 2> E:\results\dsbpe\pe_dsb_075_01.err
echo DSBPEDONE %time%
