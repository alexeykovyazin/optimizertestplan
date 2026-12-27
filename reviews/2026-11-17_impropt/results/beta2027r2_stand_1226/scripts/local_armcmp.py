"""armcmp.py <tag> <arm> ...: arms side by side, best run, seconds and fetches (M); limit counts as 60 s."""
import csv,sys
tag,arms=sys.argv[1],sys.argv[2:]; D={}
import glob
for a in arms:
    t,a2=(a.split('/') if '/' in a else (tag,a))
    for f in glob.glob('out/%s_%s_r*.csv'%(t,a2)):
        for r in csv.DictReader(open(f,encoding='utf-8')):
            k=(r['suite'],r['q']); v=[float(x)/1000 for x in (r['ms'],r['warm_ms']) if x]; ok=r['status']=='ok'
            t0=min(v) if ok and v else (40.0 if tag=='d2' else 20.0 if tag=='ct' else 40.0 if tag=='c3' else 60.0); o=D.setdefault(k,{}).get(a)
            if not o or t0<o[0]: D[k][a]=(t0,float(r['fetches'] or 0)/1e6,float(r['warm_reads'] or 0)/1e3,r['sum9'] if ok else None)
print('%-16s'%''+''.join('%16s'%a for a in arms)); S={a:[0,0,0] for a in arms}; bad=0
for k,v in D.items():
    if len(v)<len(arms): continue
    print('%-16s'%k[1]+''.join('%9.2f%6.1fM'%v[a][:2] for a in arms))
    s={v[a][3] for a in arms if v[a][3]}; bad+=len(s)>1
    for a in arms:
        for i in range(3): S[a][i]+=v[a][i]
for i,n in enumerate(('time s','fetches M','reads1 K')): print('%-16s'%n+''.join('%16.1f'%S[a][i] for a in arms))
print('result differences',bad)
