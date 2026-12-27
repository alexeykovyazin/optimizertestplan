@echo off
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=python
cd /d <STAND>
:wait
findstr /c:P1END out\p1.log >nul 2>nul && goto run
ping -n 11 127.0.0.1 >nul
goto wait
:run
%PY% -u b27_ver.py list_full.json full xUSI 1 60 tpch jcch-norm jcch-skew
%PY% -u b27_ver.py list_full.json full xUSI 1 60 dsb-s1
%PY% -u b27_ver.py list_full.json full xUSI 1 60 dsb-s2
%PY% -u b27_ver.py list_full.json full xUSI 1 60 job-light job-complex
%PY% -u b27_ver.py list_full.json full xUSI 1 60 job
%PY% -u b27_ver.py list_full.json full xUSI 1 60 ceb-imdb-regen
echo FULL2 xUSI %time%
%PY% -u b27_ver.py list_full.json full xUS 1 60 tpch jcch-norm jcch-skew
%PY% -u b27_ver.py list_full.json full xUS 1 60 dsb-s1
%PY% -u b27_ver.py list_full.json full xUS 1 60 dsb-s2
%PY% -u b27_ver.py list_full.json full xUS 1 60 job-light job-complex
%PY% -u b27_ver.py list_full.json full xUS 1 60 job
%PY% -u b27_ver.py list_full.json full xUS 1 60 ceb-imdb-regen
echo FULL2 xUS %time%
%PY% -u b27_ver.py list_full.json full xDUS 1 60 tpch jcch-norm jcch-skew
%PY% -u b27_ver.py list_full.json full xDUS 1 60 dsb-s1
%PY% -u b27_ver.py list_full.json full xDUS 1 60 dsb-s2
%PY% -u b27_ver.py list_full.json full xDUS 1 60 job-light job-complex
%PY% -u b27_ver.py list_full.json full xDUS 1 60 job
%PY% -u b27_ver.py list_full.json full xDUS 1 60 ceb-imdb-regen
echo FULL2 xDUS %time%
echo FULL2END %time%
