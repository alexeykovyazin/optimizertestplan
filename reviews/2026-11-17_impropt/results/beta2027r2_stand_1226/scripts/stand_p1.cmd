@echo off
set FB_CLIENT_DIR=C:\HQbird\Firebird50
set PY=python
cd /d <STAND>
echo start %time%
set B27_LIST=list_full.json
set B27_OUT=p16
%PY% -u b27_params.py x xD xU xS xI xDU xDS xDI xUS xUI xSI xDUS xDUI xDSI xUSI xDUSI
echo P16END %time%
%PY% -u b27_ver.py list_p1.json p1 xDUSI 1 60
echo arm p1 xDUSI %time%
%PY% -u b27_ver.py list_p1.json p1 xUSI 1 60
echo arm p1 xUSI %time%
%PY% -u b27_ver.py list_p1.json p1 xDUS 1 60
echo arm p1 xDUS %time%
%PY% -u b27_ver.py list_p1.json p1 xUS 1 60
echo arm p1 xUS %time%
%PY% -u b27_ver.py list_p1.json p1 xDUSI-w100 1 60
echo arm p1 xDUSI-w100 %time%
%PY% -u b27_ver.py list_p1.json p1 xDUSI-p400 1 60
echo arm p1 xDUSI-p400 %time%
%PY% -u b27_ver.py list_p1.json p1 xDUSI-b2000000 1 60
echo arm p1 xDUSI-b2000000 %time%
%PY% -u b27_ver.py list_p1.json p1 xDUSI-h0 1 60
echo arm p1 xDUSI-h0 %time%
echo P1END %time%
