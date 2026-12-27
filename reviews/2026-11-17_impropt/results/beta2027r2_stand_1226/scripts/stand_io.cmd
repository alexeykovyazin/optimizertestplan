@echo off
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=python
cd /d <STAND>
:wait
findstr /c:MGEND out\mg.log >nul 2>nul && goto run
ping -n 11 127.0.0.1 >nul
goto wait
:run
%PY% -u b27_ver.py list_ios.json io xDUSI 1 60
%PY% -u b27_ver.py list_ios.json io xDUS 1 60
%PY% -u b27_ver.py list_ios.json io xDUS 2 60
%PY% -u b27_ver.py list_ios.json io xDUSI 2 60
echo IOEND %time%
