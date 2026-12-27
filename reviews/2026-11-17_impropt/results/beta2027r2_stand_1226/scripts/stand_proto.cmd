@echo off
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=python
cd /d <STAND>
:wait
findstr /c:FULL2END out\full2.log >nul 2>nul && goto run
ping -n 11 127.0.0.1 >nul
goto wait
:run
set FB_COUNT_CACHE=1
set FB_DP_RISK=0.02
%PY% -u b27_ver.py list_full.json full r_RISK 1 60 tpch jcch-norm jcch-skew
%PY% -u b27_ver.py list_full.json full r_RISK 1 60 dsb-s1
%PY% -u b27_ver.py list_full.json full r_RISK 1 60 dsb-s2
%PY% -u b27_ver.py list_full.json full r_RISK 1 60 job-light job-complex
%PY% -u b27_ver.py list_full.json full r_RISK 1 60 job
%PY% -u b27_ver.py list_full.json full r_RISK 1 60 ceb-imdb-regen
echo PROTO RISK %time%
set FB_DP_RISK=
%PY% -u b27_ver.py list_p1.json p1 r_CACHE 1 60
set FB_DP_RISK=0.02
%PY% -u b27_ver.py list_p1.json p1 r_RISK 1 60
echo PROTOEND %time%
