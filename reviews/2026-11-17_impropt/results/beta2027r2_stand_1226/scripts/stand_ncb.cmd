@echo off
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=python
cd /d <STAND>
set FB_IOS_OPEN=20
%PY% -u b27_ver.py list_ncb.json ncb cDUSI 1 60
%PY% -u b27_ver.py list_ncb.json ncb nDUSI 1 60
%PY% -u b27_ver.py list_ncb.json ncb nDUSI 2 60
%PY% -u b27_ver.py list_ncb.json ncb cDUSI 2 60
echo NCBEND %time%
