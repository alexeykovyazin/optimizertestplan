@echo off
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=python
cd /d <STAND>
%PY% -u b27_ver.py list_nab.json nab nDUSI 1 60
%PY% -u b27_ver.py list_nab.json nab nDUS 1 60
%PY% -u b27_ver.py list_nab.json nab nDUS 2 60
%PY% -u b27_ver.py list_nab.json nab nDUSI 2 60
echo NABEND %time%
