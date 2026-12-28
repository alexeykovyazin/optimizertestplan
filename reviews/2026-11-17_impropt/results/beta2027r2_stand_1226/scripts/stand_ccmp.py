"""Full run with lookup price 20 (cDUSI) against price 1 (nDUSI) and without the index only scan (nDUS); ccmp.py [arm].
nDUSI and nDUS were measured some hours before, so a time difference on an equal plan shows the drift of the disk."""
import csv,json,sys
csv.field_size_limit(10**8); F=lambda v:float(v or 0)
R=lambda a:{(r['suite'],r['q']):r for r in csv.DictReader(open('out/full_%s_r1.csv'%a,encoding='utf-8',newline=''))}
arm=sys.argv[1] if len(sys.argv)>1 else 'cDUSI'; C,I,O=R(arm),R('nDUSI'),R('nDUS')
P=lambda n:{tuple(k.split('/',1)):v for k,v in json.load(open('../local/out/nplan_%s.json'%n,encoding='utf-8')).items()}
import re; norm=lambda s:re.sub(r'\(rows=[^)]*\)|\(cost=[^)]*\)|rows=[\d.]+','',s)
p20,p1,p0=[{k:norm(str(v)) for k,v in P(n).items()} for n in('o20','B_on','B_off')]
t=lambda r,c='ms':F(r[c])/1e3 if r['status']=='ok' else 60.
ks=[k for k in I if k in C and k in O]; print('queries',len(ks),'different results',[k for k in ks if len({x[k]['sum9'] for x in(C,I,O) if x[k]['status']=='ok'})>1])
print('plan of 20 = plan of 1: %d, = plan without: %d, new: %d'%(sum(p20[k]==p1[k] for k in ks),sum(p20[k]==p0[k]!=p1[k] for k in ks),sum(p20[k] not in(p1[k],p0[k]) for k in ks)))
def line(n,K):
    ok=[k for k in K if all(x[k]['status']=='ok' for x in(C,I,O))]; s=lambda c,d:' / '.join('%.0f'%(sum(F(x[k][c]) for k in ok)/d) for x in(C,I,O))
    T=lambda c:' / '.join('%.1f'%sum(t(x[k],c) for k in K) for x in(C,I,O))
    print('%-15s %4d | second %s | first %s | timeouts %s | fetch M %s | reads first K %s second K %s | writes %s marks %s'%(n,len(K),T('ms'),T('warm_ms'),'/'.join(str(sum(x[k]['status']!='ok' for k in K)) for x in(C,I,O)),s('fetches',1e6),s('warm_reads',1e3),s('reads',1e3),s('writes',1),s('marks',1)))
print('columns: price 20 / price 1 / without')
for s in dict.fromkeys(k[0] for k in ks): line(s,[k for k in ks if k[0]==s])
line('ALL',ks); line('plan = price 1',[k for k in ks if p20[k]==p1[k]]); line('plan = without',[k for k in ks if p20[k]==p0[k]!=p1[k]]); line('new plan',[k for k in ks if p20[k] not in(p1[k],p0[k])]); line('all plans equal',[k for k in ks if p20[k]==p1[k]==p0[k]])
for h,X,px in(('against price 1',I,p1),('against without',O,p0)):
    K=[k for k in ks if p20[k]!=px[k]]; fa=[k for k in K if t(X[k])-t(C[k])>.2 and t(C[k])<.8*t(X[k])]; sl=[k for k in K if t(C[k])-t(X[k])>.2 and t(C[k])>1.25*t(X[k])]
    print('%s: other plan %d, clear faster %d %.1f s, clear slower %d %.1f s'%(h,len(K),len(fa),sum(t(C[k])-t(X[k]) for k in fa),len(sl),sum(t(C[k])-t(X[k]) for k in sl)))
    for k in sorted(K,key=lambda k:-abs(t(C[k])-t(X[k])))[:22]: print('  %-15s %-15s s %5.1f / %5.1f / %5.1f | fetch M %6.2f / %6.2f / %6.2f | reads K %5.0f / %5.0f / %5.0f'%(*k,*(t(x[k]) for x in(C,I,O)),*(F(x[k]['fetches'])/1e6 for x in(C,I,O)),*(F(x[k]['reads'])/1e3 for x in(C,I,O))))
