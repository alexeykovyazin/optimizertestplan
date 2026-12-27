"""Full run: beta against prototype, split by plan (executed plan in the trace) - same plan or another plan."""
import csv,collections,re,json,os
csv.field_size_limit(10**8)
R=lambda a:{(r['suite'],r['q']):r for r in csv.DictReader(open('out/full_%s_r1.csv'%a,encoding='utf-8',newline=''))}
DB=lambda s:'tpch' if s=='tpch' else 'jcch' if s[:4]=='jcch' else 'dsb' if s[:3]=='dsb' else 'imdb'
def plans(a):
    P={}
    for d in('imdb','jcch','tpch','dsb'):
        t=open('../local/strace/full_%s_r1_%s.log'%(a,d),encoding='utf-8',errors='replace').read().replace('\r','')
        for r in re.split(r'\n(?=\d{4}-\d\d-\d\dT[\d:.]+ \()',t):
            if '^^^' not in r: continue
            h,b=r.split('^^^',1); m=re.search(r'\n-{20,}\n(.*)$',h,re.S)
            if not m: continue
            pl=[re.sub(r'\(rows=[^)]*\)|\(cached\)|\(record length[^)]*\)|\(counted streams[^)]*\)|\s+$','',l) for l in b.split('\n') if '->' in l]
            P[(d,' '.join(m.group(1).split()).rstrip(';').strip())]='\n'.join(re.sub(r'\s+',' ',l) if 0 else l.rstrip() for l in pl)
    return P
A,K=R('B9'),R('r_RISK'); pa,pk=plans('B9'),plans('r_RISK'); print(len(pa),len(pk))
import importlib.util,sys
sys.path.insert(0,'../local'); _s=importlib.util.spec_from_file_location('lb','../local/b27.py'); lb=importlib.util.module_from_spec(_s); _s.loader.exec_module(lb)
def sql_of(a,q):
    try: return lb.sql_of(a,q)
    except (KeyError,FileNotFoundError):
        for r in ROOTS:
            f=os.path.join(r,a,q+'.sql')
            if os.path.exists(f): return open(f,encoding='utf-8').read()
        return '@@none'
ROOTS=[d for d,_,_ in os.walk(r'<REPO>') if os.path.isdir(os.path.join(d,'dsb-s1'))]; print(ROOTS[:3])
t=lambda r: float(r['ms'])/1e3 if r['status']=='ok' else 60.
S=collections.defaultdict(collections.Counter); miss=0; ch=[]
for k in A:
    q=(DB(k[0]),' '.join(sql_of(*k).split()).rstrip(';').strip())
    x,y=pa.get(q),pk.get(q)
    if x is None or y is None: miss+=1; g='?'
    else: g='same' if re.sub(r'\s','',x)==re.sub(r'\s','',y) else 'other'
    a,b=t(A[k]),t(K[k])
    for n in((k[0],g),('ALL',g)):
        s=S[n]; s['n']+=1; s['a']+=a; s['b']+=b; s['f']+=a-b>.2 and b<.8*a; s['s']+=b-a>.2 and b>1.25*a
        if A[k]['status']==K[k]['status']=='ok': s['fa']+=float(A[k]['fetches']); s['fb']+=float(K[k]['fetches'])
    if g=='other': ch.append((b-a,k,a,b))
print('no plan',miss)
for n,s in sorted(S.items()): print('%-15s %-5s n %4d beta %7.1f proto %7.1f %.2f fetch %7.1f %7.1f faster %d slower %d'%(*n,s['n'],s['a'],s['b'],s['b']/max(s['a'],.01),s['fa']/1e6,s['fb']/1e6,s['f'],s['s']))
json.dump([[k[0],k[1],a,b] for d,k,a,b in ch],open('risk_changed.json','w'))
