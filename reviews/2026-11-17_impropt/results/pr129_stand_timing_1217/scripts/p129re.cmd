@echo off
rem p129re.cmd - waits for the end of p129ab.cmd (E:\fbdata\P129.done), then times again the 17 SQLStorm queries
rem whose time differed by more than 1.25 times with the same plan: roots pb15_x and pp129_x, 3 rounds, limit 90 s.
set PY=%LOCALAPPDATA%\Programs\Python\Python313\python.exe
echo wait %date% %time%
:wait
if exist E:\fbdata\P129.done goto run
ping -n 61 127.0.0.1 >nul
goto wait
:run
echo start %date% %time%
ping -n 121 127.0.0.1 >nul
copy /y E:\fbdata\p129_relist.txt E:\sqlstorm\ab6\p129_relist.txt >nul
cd /d E:\sqlstorm\ab6
set AB_ROOTS=pp129_x,pb15_x
set AB_LIST=p129_relist.txt
set TQ_TIMEOUT=90
%PY% ab6_stand2.py 3 99999 p129re
echo P129REDONE %date% %time%
