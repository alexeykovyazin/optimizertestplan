@echo off
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=python
cd /d <STAND>
:wait
findstr /c:PROTOEND out\proto.log >nul 2>nul && goto run
ping -n 11 127.0.0.1 >nul
goto wait
:run
set FB_COUNT_CACHE=1
%PY% -u b27_ver.py list_ctlv.json ct r_CACHE 1 60
set FB_DP_RISK=0.02
%PY% -u b27_ver.py list_ctlv.json ct r_RISK 1 60
set FB_DP_RISK=
set FB_COUNT_CACHE=
%PY% -u b27_ver.py list_ctlv.json ct xUSI 1 60
echo CTLEND %time%
