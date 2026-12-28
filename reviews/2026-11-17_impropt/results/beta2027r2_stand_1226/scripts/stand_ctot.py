"""Total of the 865 queries without the drift of the stand: runs with the same plan of a query are one group,
the time of a variant is the best (or the median) of all runs of its group. Tags: full, nab, nop, ncb."""
import csv,json,re,glob,os,collections,statistics as st
csv.field_size_limit(10**8); F=lambda v:float(v or 0)
norm=lambda s:re.sub(r'\(rows=[^)]*\)|\(cost=[^)]*\)|rows=[\d.]+','',s)
P=lambda n:{tuple(k.split('/',1)):norm(str(v)) for k,v in json.load(open('../local/out/nplan_%s.json'%n,encoding='utf-8')).items()}
PL={'cDUSI':P('o20'),'nDUSI':P('B_on'),'nDUS':P('B_off')}; T=collections.defaultdict(list); full={}; bad=collections.defaultdict(set)
for f in sorted(glob.glob('out/*_r?.csv')):
    m=re.match(r'(full|nab|nop|ncb)_(cDUSI|nDUSI|nDUS)_r\d\.csv',os.path.basename(f))
    if not m: continue
    for r in csv.DictReader(open(f,encoding='utf-8',newline='')):
        k=(r['suite'],r['q']); T[k,PL[m[2]][k]].append(F(r['ms'])/1e3 if r['status']=='ok' else 60.)
        if r['status']=='ok': bad[k].add(r['sum9'])
        if m[1]=='full': full[k,m[2]]=r
ks=[k for k in PL['nDUS'] if (k,'cDUSI') in full]; A=['cDUSI','nDUSI','nDUS']
print('queries',len(ks),'different results in all runs',[k for k in ks if len(bad[k])>1])
for n,fn in(('best',min),('median',st.median)):
    v=lambda a,k:fn(T[k,PL[a][k]]); print(n)
    for s in list(dict.fromkeys(k[0] for k in ks))+['ALL']:
        K=[k for k in ks if s in('ALL',k[0])]; print('  %-15s %4d  20: %7.1f  1: %7.1f  off: %7.1f'%(s,len(K),*(sum(v(a,k) for k in K) for a in A)))
v=lambda a,k:min(T[k,PL[a][k]])
for a,b in(('cDUSI','nDUSI'),('cDUSI','nDUS'),('nDUSI','nDUS')):
    K=[k for k in ks if PL[a][k]!=PL[b][k]]; X=lambda a,k:T[k,PL[a][k]]
    fa=[k for k in K if max(X(a,k))<.8*min(X(b,k)) and v(b,k)-v(a,k)>.2]; sl=[k for k in K if max(X(b,k))<.8*min(X(a,k)) and v(a,k)-v(b,k)>.2]
    print('%s against %s: other plan %d, clear faster in all runs %d %.1f s, clear slower %d %.1f s'%(a,b,len(K),len(fa),sum(v(a,k)-v(b,k) for k in fa),len(sl),sum(v(a,k)-v(b,k) for k in sl)))
    for k in sorted(fa+sl,key=lambda k:-abs(v(a,k)-v(b,k)))[:24]: print('   %-15s %-15s %5.1f / %5.1f'%(*k,v(a,k),v(b,k)))
