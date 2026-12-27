@echo off
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=python
cd /d <STAND>
:wait
findstr /c:MAINEND out\main.log >nul 2>nul && goto run
ping -n 11 127.0.0.1 >nul
goto wait
:run
echo start %time%
%PY% -u b27_params.py P5 B5 B9 oD oU oS oI mD mU mS mI
echo PARAMSEND %time%
%PY% -u b27_ver.py list_ssv.json ver B9 1 60
%PY% -u b27_ver.py list_ssv.json ver P5 1 60
%PY% -u b27_ver.py list_ssv.json ver P5 2 60
%PY% -u b27_ver.py list_ssv.json ver B9 2 60
echo VEREND %time%
%PY% -u b27_ver.py list_full.json full P5 1 60 tpch jcch-norm jcch-skew
echo arm full P5 tpch jcch-norm jcch-skew %time%
%PY% -u b27_ver.py list_full.json full B9 1 60 tpch jcch-norm jcch-skew
echo arm full B9 tpch jcch-norm jcch-skew %time%
%PY% -u b27_ver.py list_full.json full B9 1 60 dsb-s1
echo arm full B9 dsb-s1 %time%
%PY% -u b27_ver.py list_full.json full P5 1 60 dsb-s1
echo arm full P5 dsb-s1 %time%
%PY% -u b27_ver.py list_full.json full P5 1 60 dsb-s2
echo arm full P5 dsb-s2 %time%
%PY% -u b27_ver.py list_full.json full B9 1 60 dsb-s2
echo arm full B9 dsb-s2 %time%
%PY% -u b27_ver.py list_full.json full B9 1 60 job-light job-complex
echo arm full B9 job-light job-complex %time%
%PY% -u b27_ver.py list_full.json full P5 1 60 job-light job-complex
echo arm full P5 job-light job-complex %time%
%PY% -u b27_ver.py list_full.json full P5 1 60 job
echo arm full P5 job %time%
%PY% -u b27_ver.py list_full.json full B9 1 60 job
echo arm full B9 job %time%
%PY% -u b27_ver.py list_full.json full B9 1 60 ceb-imdb-regen
echo arm full B9 ceb-imdb-regen %time%
%PY% -u b27_ver.py list_full.json full P5 1 60 ceb-imdb-regen
echo arm full P5 ceb-imdb-regen %time%
echo FULLEND %time%
