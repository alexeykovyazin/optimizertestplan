import json
S=["tpch jcch-norm jcch-skew","dsb-s1","dsb-s2","job-light job-complex","job","ceb-imdb-regen"]
H="""@echo off
set FB_CLIENT_DIR=C:\\HQbird\\Firebird50
set PY=python
cd /d E:\\beta27
echo start %time%
"""
t=H
for i,s in enumerate(S):            # the order of the arms changes from group to group, the disk speed drifts
    for a in (("nDUSI","nDUS") if i%2==0 else ("nDUS","nDUSI")):
        t+="%%PY%% -u b27_ver.py list_full.json full %s 1 60 %s\necho arm %s %s %%time%%\n"%(a,s,a,s)
t+="echo NFULLEND %time%\n"
open('nfull.cmd','w',newline='').write(t.replace('\n','\r\n'))
