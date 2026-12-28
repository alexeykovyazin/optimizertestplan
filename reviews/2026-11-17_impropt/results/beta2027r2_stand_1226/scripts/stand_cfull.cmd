@echo off
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=python
cd /d <STAND>
set FB_IOS_OPEN=20
echo start %time%
%PY% -u b27_ver.py list_full.json full cDUSI 1 60 tpch jcch-norm jcch-skew
echo arm cDUSI tpch jcch-norm jcch-skew %time%
%PY% -u b27_ver.py list_full.json full cDUSI 1 60 dsb-s1
echo arm cDUSI dsb-s1 %time%
%PY% -u b27_ver.py list_full.json full cDUSI 1 60 dsb-s2
echo arm cDUSI dsb-s2 %time%
%PY% -u b27_ver.py list_full.json full cDUSI 1 60 job-light job-complex
echo arm cDUSI job-light job-complex %time%
%PY% -u b27_ver.py list_full.json full cDUSI 1 60 job
echo arm cDUSI job %time%
%PY% -u b27_ver.py list_full.json full cDUSI 1 60 ceb-imdb-regen
echo arm cDUSI ceb-imdb-regen %time%
echo CFULLEND %time%
