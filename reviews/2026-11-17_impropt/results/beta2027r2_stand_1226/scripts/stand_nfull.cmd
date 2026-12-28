@echo off
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=python
cd /d <STAND>
echo start %time%
%PY% -u b27_ver.py list_full.json full nDUSI 1 60 tpch jcch-norm jcch-skew
echo arm nDUSI tpch jcch-norm jcch-skew %time%
%PY% -u b27_ver.py list_full.json full nDUS 1 60 tpch jcch-norm jcch-skew
echo arm nDUS tpch jcch-norm jcch-skew %time%
%PY% -u b27_ver.py list_full.json full nDUS 1 60 dsb-s1
echo arm nDUS dsb-s1 %time%
%PY% -u b27_ver.py list_full.json full nDUSI 1 60 dsb-s1
echo arm nDUSI dsb-s1 %time%
%PY% -u b27_ver.py list_full.json full nDUSI 1 60 dsb-s2
echo arm nDUSI dsb-s2 %time%
%PY% -u b27_ver.py list_full.json full nDUS 1 60 dsb-s2
echo arm nDUS dsb-s2 %time%
%PY% -u b27_ver.py list_full.json full nDUS 1 60 job-light job-complex
echo arm nDUS job-light job-complex %time%
%PY% -u b27_ver.py list_full.json full nDUSI 1 60 job-light job-complex
echo arm nDUSI job-light job-complex %time%
%PY% -u b27_ver.py list_full.json full nDUSI 1 60 job
echo arm nDUSI job %time%
%PY% -u b27_ver.py list_full.json full nDUS 1 60 job
echo arm nDUS job %time%
%PY% -u b27_ver.py list_full.json full nDUS 1 60 ceb-imdb-regen
echo arm nDUS ceb-imdb-regen %time%
%PY% -u b27_ver.py list_full.json full nDUSI 1 60 ceb-imdb-regen
echo arm nDUSI ceb-imdb-regen %time%
echo NFULLEND %time%
