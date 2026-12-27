@echo off
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=python
set M=powershell -NoProfile -ExecutionPolicy Bypass -File <STAND>\mem_now.ps1
cd /d <STAND>
:wait
findstr /c:IOEND out\io.log >nul 2>nul && goto run
ping -n 11 127.0.0.1 >nul
goto wait
:run
%M%
%PY% -u b27_ver.py list_dsk.json ds xDUSI 1 60
%PY% -u b27_ver.py list_dsk.json ds xDUSI 2 60
%M%
echo PAUSE %time%
ping -n 601 127.0.0.1 >nul
%M%
%PY% -u b27_ver.py list_dsk.json ds xDUSI 3 60
%PY% -u b27_ver.py list_dsk.json ds xDUSI 4 60
%M%
echo DSEND %time%
