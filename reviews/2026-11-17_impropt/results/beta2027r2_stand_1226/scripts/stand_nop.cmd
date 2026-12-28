@echo off
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=python
cd /d <STAND>
:wait
findstr /c:NABEND out\nab.log >nul 2>nul && goto run
ping -n 11 127.0.0.1 >nul
goto wait
:run
set FB_IOS_OPEN=20
%PY% -u b27_ver.py list_nop.json nop nDUSI 1 60
%PY% -u b27_ver.py list_nop.json nop cDUSI 1 60
%PY% -u b27_ver.py list_nop.json nop nDUS 1 60
%PY% -u b27_ver.py list_nop.json nop cDUSI 2 60
%PY% -u b27_ver.py list_nop.json nop nDUSI 2 60
echo NOPEND %time%
