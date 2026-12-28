"""New index only scan: same build, on (nDUSI) against off (nDUS), one run of 865 queries, arms back to back per group.
Last part: the old beta 18eb90a0cb of 27.12 (on: full_B9, off: full_xDUS) for the same queries."""
import csv,json,collections,sys
csv.field_size_limit(10**8); F=lambda v:float(v or 0)
R=lambda a:{(r['suite'],r['q']):r for r in csv.DictReader(open('out/full_%s_r1.csv'%a,encoding='utf-8',newline=''))}
I,O,OI,OO=R('nDUSI'),R('nDUS'),R('B9'),R('xDUS'); ch={(a,b) for a,b,_ in json.load(open('list_nios.json'))}
t=lambda r,c='ms':F(r[c])/1e3 if r['status']=='ok' else 60.
ks=[k for k in I if k in O]; print('queries',len(ks),'other plan (local prepare)',sum(k in ch for k in ks))
bad=[k for k in ks if len({x[k]['sum9'] for x in(I,O,OI,OO) if k in x and x[k]['status']=='ok'})>1]; print('different results',bad)
def line(n,K):
    ok=[k for k in K if I[k]['status']==O[k]['status']=='ok']; s=lambda A,c:sum(F(A[k][c]) for k in ok)
    fa=[k for k in K if t(O[k])-t(I[k])>.2 and t(I[k])<.8*t(O[k])]; sl=[k for k in K if t(I[k])-t(O[k])>.2 and t(I[k])>1.25*t(O[k])]
    a,b=sum(t(I[k]) for k in K),sum(t(O[k]) for k in K); a1,b1=sum(t(I[k],'warm_ms') for k in K),sum(t(O[k],'warm_ms') for k in K)
    print('%-16s %4d | s on %7.1f off %7.1f %5.2f | first on %7.1f off %7.1f | to %d %d | fast %3d %7.1f slow %3d %7.1f | fetch M %7.1f %7.1f | rd1 K %7.0f %7.0f | rd2 K %7.0f %7.0f | wr %d %d mk %d %d | old beta on %7.1f off %7.1f'%(n,len(K),a,b,a/max(b,.01),a1,b1,sum(I[k]['status']!='ok' for k in K),sum(O[k]['status']!='ok' for k in K),len(fa),sum(t(I[k])-t(O[k]) for k in fa),len(sl),sum(t(I[k])-t(O[k]) for k in sl),s(I,'fetches')/1e6,s(O,'fetches')/1e6,s(I,'warm_reads')/1e3,s(O,'warm_reads')/1e3,s(I,'reads')/1e3,s(O,'reads')/1e3,s(I,'writes'),s(O,'writes'),s(I,'marks'),s(O,'marks'),sum(t(OI[k]) for k in K if k in OI),sum(t(OO[k]) for k in K if k in OO)))
for s in dict.fromkeys(k[0] for k in ks): line(s,[k for k in ks if k[0]==s])
line('ALL',ks); line('other plan',[k for k in ks if k in ch]); line('same plan',[k for k in ks if k not in ch])
D=sorted(ks,key=lambda k:t(I[k])-t(O[k]))
for h,L in(('faster',D[:15]),('slower',D[::-1][:20])):
    print(h)
    for k in L: print('  %-15s %-16s on %5.1f off %5.1f | first %5.1f %5.1f | fetch %6.2f %6.2f M | reads %6.0f %6.0f K | old on %5.1f off %5.1f %s'%(*k,t(I[k]),t(O[k]),t(I[k],'warm_ms'),t(O[k],'warm_ms'),F(I[k]['fetches'])/1e6,F(O[k]['fetches'])/1e6,F(I[k]['reads'])/1e3,F(O[k]['reads'])/1e3,t(OI[k]),t(OO[k]),'plan' if k in ch else ''))
