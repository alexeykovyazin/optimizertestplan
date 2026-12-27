"""Arms of the parameter check side by side: seconds of the second run (60 = limit), fetches."""
import csv,glob,re,sys
csv.field_size_limit(10**8); tag=sys.argv[1]
A={}
for f in sorted(glob.glob('out/%s_*_r1.csv'%tag)): A[re.search(tag+r'_(.*)_r1',f).group(1)]={r['q']:r for r in csv.DictReader(open(f,encoding='utf-8',newline=''))}
A={'P5':{r['q']:r for r in csv.DictReader(open('out/full_P5_r1.csv',encoding='utf-8',newline=''))},**A}
qs=[q for q in max((list(a) for n,a in A.items() if n!='P5'),key=len)]
t=lambda r:float(r['ms'])/1e3 if r['status']=='ok' else 60.0
print('%-16s'%''+' '.join('%14s'%a for a in A)); S={a:0 for a in A}
for q in qs:
    l='%-16s'%q
    for a,d in A.items():
        if q in d: S[a]+=t(d[q]); l+=' %6.2f %6.1fM'%(t(d[q]),float(d[q]['fetches'] or 0)/1e6)
        else: l+=' '*15
    print(l)
print('%-16s'%'sum'+' '.join('%14.1f'%S[a] for a in A))
