@echo off
rem aa1218.cmd - A/A check of the slow SQLStorm queries 20662, 20654, 14602.
rem Roots: pb15_x = r15d DLL, pa15_x = the same r15d DLL (pure A/A), pr15_x = bc68e5a9df built again,
rem pp129_x = p129 DLL, pq129_x = 69b13848ff built again. 5 passes, the order of the roots turns every pass,
rem 2 runs of each query per pass, limit 120 s. Embedded roots only, the service and its engine are not changed.
set PY=%LOCALAPPDATA%\Programs\Python\Python313\python.exe
set AB=E:\sqlstorm\ab6
echo start %date% %time%
for %%r in (pa15_x pr15_x pq129_x) do if exist %AB%\%%r rmdir /s /q %AB%\%%r
xcopy /e /i /q %AB%\pb15_x %AB%\pa15_x >nul
xcopy /e /i /q %AB%\pb15_x %AB%\pr15_x >nul
xcopy /e /i /q %AB%\pb15_x %AB%\pq129_x >nul
copy /y E:\fbdata\engine13_aa15.dll %AB%\pr15_x\plugins\engine13.dll >nul
copy /y E:\fbdata\engine13_aa129.dll %AB%\pq129_x\plugins\engine13.dll >nul
certutil -hashfile %AB%\pb15_x\plugins\engine13.dll MD5 | findstr /v :
certutil -hashfile %AB%\pa15_x\plugins\engine13.dll MD5 | findstr /v :
certutil -hashfile %AB%\pr15_x\plugins\engine13.dll MD5 | findstr /v :
certutil -hashfile %AB%\pp129_x\plugins\engine13.dll MD5 | findstr /v :
certutil -hashfile %AB%\pq129_x\plugins\engine13.dll MD5 | findstr /v :
copy /y E:\fbdata\p129_xlist.txt %AB%\p129_xlist.txt >nul
cd /d %AB%
set AB_LIST=p129_xlist.txt
set TQ_TIMEOUT=120
set AB_ROOTS=pb15_x,pa15_x,pr15_x,pp129_x,pq129_x
%PY% ab6_stand2.py 2 99999 aa1
set AB_ROOTS=pq129_x,pb15_x,pa15_x,pr15_x,pp129_x
%PY% ab6_stand2.py 2 99999 aa2
set AB_ROOTS=pp129_x,pq129_x,pb15_x,pa15_x,pr15_x
%PY% ab6_stand2.py 2 99999 aa3
set AB_ROOTS=pr15_x,pp129_x,pq129_x,pb15_x,pa15_x
%PY% ab6_stand2.py 2 99999 aa4
set AB_ROOTS=pa15_x,pr15_x,pp129_x,pq129_x,pb15_x
%PY% ab6_stand2.py 2 99999 aa5
echo AADONE %date% %time%
