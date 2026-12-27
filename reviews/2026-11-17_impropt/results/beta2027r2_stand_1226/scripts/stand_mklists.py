import json,random,re
import pandas as pd, glob
from cmpplans import load,norm
P,N=load('P5'),load('B9')
ch=[tuple(x) for x in json.load(open('changed.json'))]
t={(a,b):c for a,b,c in json.load(open('p129times.json'))}
W0={'scale','synthetic','stats-ceb-subplans'}      # no warm-up run, as in the run of 17.12
L=[]
syn=sorted({k[1] for k in t if k[0]=='synthetic'})  # the 100 queries of the earlier runs
for s,q in ch:
    if s in('dsb-s1','sqlstorm'): continue          # dsb-s1 is a subset of dsb-s2 (same texts)
    if s=='synthetic' and q not in syn: continue
    L.append([s,q,0 if s in W0 else 1])
ss=[k for k in ch if k[0]=='sqlstorm']
ios=[k for k in ss if P[k].get('plan')==N[k].get('plan') and 'Index Only Scan' in N[k].get('dplan','')]
oth=[k for k in ss if k not in set(ios)]
r=random.Random(2027)
pick=sorted(r.sample(oth,45)+r.sample(ios,15),key=lambda k:int(k[1]))
L+=[[s,q,1] for s,q in pick]
json.dump(L,open('list_chg.json','w'))
import collections; print(collections.Counter(x[0] for x in L), len(ios),len(oth))
# top 10 by fetches of the earlier results
E='E:/Projects_Big/optimizertestplan/'; Q=E+'reviews/2026-11-24_tpch_gap/results/page_copy_1219/'; B=E+'results/baselines/'
f={}
a=pd.concat([pd.read_csv(x) for x in glob.glob(Q+'spr1_spr0_all_*_r1.csv')]); f['tpch']=a[a.kind=='measured'].set_index('qid').fetches
d=pd.read_csv(Q+'sprd_queries.csv'); f['dsb-s2']=d[d.suite=='dsb-s2'].set_index('query').fetches_off
f['job-light']=pd.read_csv(Q+'sprj_queries.csv').set_index('query').fetches_off
f['job']=pd.read_csv(E+'results/job_time_compare/times_pg_vs_fb.csv',dtype={'qid':str}).set_index('qid').fetches
for s,p in (('jcch-norm','1bb2761caa0a/jcch-norm.executed'),('jcch-skew','1bb2761caa0a/jcch-skew.executed'),('ceb-imdb-regen','8e23f5f87eea/ceb-imdb-regen.executed'),('scale','8e23f5f87eea/scale.executed')):
    f[s]=pd.read_parquet(B+p+'.parquet').set_index('query_id').fetches
x=pd.read_parquet(B+'8d618622f064/executed.parquet')
for s in ('stats-ceb','stats-ceb-single','stats-ceb-subplans'): f[s]=x[x.suite==s].set_index('query_id').fetches
T=[];old={}
for s in f:
    for q,v in f[s].dropna().sort_values(ascending=False).head(10).items():
        assert (s,q) in P,(s,q); T.append([s,q,1]); old[s+'/'+q]=int(v)
for s in ('job-complex','synthetic'):               # no fetches measured earlier: the longest of 17.12
    for q in sorted((k for k in t if k[0]==s),key=lambda k:-t[k])[:10]: T.append([s,q[1],1])
R=E+'reviews/2026-11-17_impropt/results/pr129_stand_timing_1217/raw/p129_pp129_x.txt'
m=[]
for l in open(R,encoding='utf-8'):
    g=re.match(r'(\d+)\.sql rows (-?\d+) (.*) plan \S+ times (.*)',l)
    if g and int(g.group(2))>=0: m.append((min(map(float,g.group(4).split())),g.group(1)))
T+=[['sqlstorm',q,1] for _,q in sorted(m,reverse=True)[:10]]
json.dump(T,open('list_top.json','w')); json.dump(old,open('top_oldfetches.json','w'))
print(collections.Counter(x[0] for x in T), len(T)); print(sum(t.get((s,q),0) for s,q,_ in T), 'sum of earlier p129 times, top list')
cs={tuple(x) for x in ch}; print('top queries with changed plan',sum((s,q) in cs for s,q,_ in T))
