@echo off
rem p129x.cmd - waits for the end of pg1217.cmd (PG1217DONE in E:\results\pg1217.log), then times again the SQLStorm
rem queries 20662, 20654 and 14602: the same detailed plan on both builds, but 20662 was 1.4-1.5 times slower on
rem pp129_x in p129ab and p129re. Roots pb15_x and pp129_x, 5 rounds, the order of the roots changes every step,
rem limit 120 s.
set PY=%LOCALAPPDATA%\Programs\Python\Python313\python.exe
echo wait %date% %time%
:wait
findstr /c:PG1217DONE E:\results\pg1217.log >nul 2>nul && goto run
ping -n 61 127.0.0.1 >nul
goto wait
:run
echo start %date% %time%
ping -n 61 127.0.0.1 >nul
copy /y E:\fbdata\p129_xlist.txt E:\sqlstorm\ab6\p129_xlist.txt >nul
cd /d E:\sqlstorm\ab6
set AB_ROOTS=pb15_x,pp129_x
set AB_LIST=p129_xlist.txt
set TQ_TIMEOUT=120
%PY% ab6_stand2.py 5 99999 p129x
echo P129XDONE %date% %time%
