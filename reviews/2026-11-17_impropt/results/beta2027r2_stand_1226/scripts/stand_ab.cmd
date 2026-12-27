@echo off
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=python
cd /d <STAND>
:wait
findstr /c:CTLEND out\ctl.log >nul 2>nul && goto run
ping -n 11 127.0.0.1 >nul
goto wait
:run
start "" /b powershell -NoProfile -ExecutionPolicy Bypass -File <STAND>\clock.ps1
echo HOT %time%
%PY% -u b27_ver.py list_full.json ab r_PLAIN 1 60 tpch jcch-norm
%PY% -u b27_ver.py list_full.json ab xDUSI 1 60 tpch jcch-norm
%PY% -u b27_ver.py list_full.json ab r_PLAIN 2 60 tpch jcch-norm
%PY% -u b27_ver.py list_full.json ab xDUSI 2 60 tpch jcch-norm
echo PAUSE %time%
ping -n 601 127.0.0.1 >nul
echo COOL %time%
%PY% -u b27_ver.py list_full.json ab xDUSI 3 60 tpch jcch-norm
echo ABEND %time%
