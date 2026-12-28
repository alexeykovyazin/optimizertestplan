import json
S=["tpch jcch-norm jcch-skew","dsb-s1","dsb-s2","job-light job-complex","job","ceb-imdb-regen"]
t="""@echo off
set FB_CLIENT_DIR=C:\\HQbird\\Firebird50
set PY=python
cd /d E:\\beta27
set FB_IOS_OPEN=20
echo start %time%
"""
for s in S: t+="%%PY%% -u b27_ver.py list_full.json full cDUSI 1 60 %s\necho arm cDUSI %s %%time%%\n"%(s,s)
t+="echo CFULLEND %time%\n"
open('cfull.cmd','w',newline='').write(t.replace('\n','\r\n'))
