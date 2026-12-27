"""Full run: beta against p129 of the same night and against p129 of 17.12."""
import csv,json,collections,sys
csv.field_size_limit(10**8)
R=lambda a:{(r['suite'],r['q']):r for r in csv.DictReader(open('out/full_%s_r1.csv'%a,encoding='utf-8',newline=''))}
arms=sys.argv[1:] or ['B9']
P=R('P5'); old={(a,b):c for a,b,c in json.load(open('p129times.json'))}; at={(a,b):c for a,b,c in json.load(open('attr_stand.json'))}
f=lambda r,k:float(r[k] or 0); LIM=60.0
t=lambda r: f(r,'ms')/1e3 if r['status']=='ok' else LIM
out=[]
for arm in arms:
    B=R(arm); S=collections.OrderedDict()
    for k,p in P.items():
        if k not in B: continue
        b=B[k]; s=S.setdefault(k[0],collections.Counter()); s['n']+=1; s['pto']+=p['status']!='ok'; s['bto']+=b['status']!='ok'
        s['p']+=t(p); s['b']+=t(b); s['old']+=old.get(k,0)
        if p['status']==b['status']=='ok':
            s['res']+=(p['rows'],p['sum9'])!=(b['rows'],b['sum9'])
            for c in('fetches','reads','warm_reads','writes','marks'): s['p'+c]+=f(p,c); s['b'+c]+=f(b,c)
        d=t(b)-t(p); s['slow']+=d>.2 and t(b)>1.25*t(p); s['fast']+=d<-.2 and t(b)<.8*t(p); s['slowsum']+=d if d>.2 and t(b)>1.25*t(p) else 0
        out.append((d,k,p,b,arm))
    T=collections.Counter()
    for s in S.values(): T.update(s)
    print('arm',arm); print('%-16s %4s %8s | %8s %8s %5s | %3s %3s | %4s %4s %7s | %7s %7s | %7s %7s | %7s %7s | wr mk res'%('suite','n','17.12 s','P5 s',arm+' s','ratio','Pto','Bto','fast','slow','slow s','fetP M','fetB M','rd1P K','rd1B K','rd2P K','rd2B K'))
    for n,s in list(S.items())+[('ALL',T)]:
        print('%-16s %4d %8.1f | %8.1f %8.1f %5.2f | %3d %3d | %4d %4d %7.1f | %7.1f %7.1f | %7.1f %7.1f | %7.1f %7.1f | %d %d %d'%(n,s['n'],s['old'],s['p'],s['b'],s['b']/s['p'],s['pto'],s['bto'],s['fast'],s['slow'],s['slowsum'],s['pfetches']/1e6,s['bfetches']/1e6,s['pwarm_reads']/1e3,s['bwarm_reads']/1e3,s['preads']/1e3,s['breads']/1e3,s['bwrites'],s['bmarks'],s['res']))
if __name__=='__main__' and arms==['B9']:
    out.sort(key=lambda x:-x[0])
    by=collections.defaultdict(list)
    for x in out: by[x[1][0]].append(x)
    for s,l in by.items():
        print(s)
        for d,k,p,b,_ in l[:6]:
            if d>.1: print('   %-16s 17.12 %6.2f | P5 %6.2f %6.2f | B9 %6.2f %6.2f %s | fetch %6.2f %6.2f | reads1 %6.1f %6.1f | %s'%(k[1],old.get(k,0),f(p,'warm_ms')/1e3,t(p),f(b,'warm_ms')/1e3,t(b),'' if b['status']=='ok' else b['status'],f(p,'fetches')/1e6,f(b,'fetches')/1e6,f(p,'warm_reads')/1e3,f(b,'warm_reads')/1e3,at.get(k,'?')))
