@echo off
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=python
cd /d <STAND>
:wait
findstr /c:ABEND out\ab.log >nul 2>nul && goto run
ping -n 11 127.0.0.1 >nul
goto wait
:run
copy /y engine13_r10.dll betaR\plugins\engine13.dll
set FB_COUNT_CACHE=1
%PY% -u b27_ver.py list_mg.json mg r_CACHE 1 60
set FB_DP_RISK=0.02
set FB_DP_MARGIN=0.02
%PY% -u b27_ver.py list_mg.json mg r_MARGIN 1 60
echo MGMAIN %time%
set FB_DP_LOG=<STAND>\out\dp_jcch.log
%PY% -u b27_ver.py list_mgj.json mj r_MARGIN 1 60
set FB_DP_LOG=
echo MGEND %time%
