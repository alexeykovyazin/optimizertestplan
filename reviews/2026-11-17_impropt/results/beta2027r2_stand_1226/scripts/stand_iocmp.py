"""IndexOnlyScan on (xDUSI) against off (xDUS), order of runs: on, off, off, on. First (cold) and second (warm) start."""
import csv,collections
csv.field_size_limit(10**8)
R=lambda f:{(r['suite'],r['q']):r for r in csv.DictReader(open('out/%s.csv'%f,encoding='utf-8',newline=''))}
I=[R('io_xDUSI_r1'),R('io_xDUSI_r2')]; O=[R('io_xDUS_r1'),R('io_xDUS_r2')]
F=float; t=lambda r,c='ms': F(r[c])/1e3 if r['status']=='ok' and r[c] else 60.
ks=list(I[0]); al=I+O; print('n',len(ks),[len(x) for x in al])
print('diff',[k for k in ks if len({x[k]['sum9'] for x in al if x[k]['status']=='ok'})>1])
for n,A in zip(('on r1','on r2','off r1','off r2'),al):
    ok=[k for k in ks if all(x[k]['status']=='ok' for x in al)]
    print('%-7s second %.1f s first %.1f s timeouts %s | common %d fetch %.1fM reads %.0fK warm-reads %.0fK'%(n,sum(t(A[k]) for k in ks),sum(t(A[k],'warm_ms') for k in ks),[k[1] for k in ks if A[k]['status']!='ok'],len(ok),sum(F(A[k]['fetches']) for k in ok)/1e6,sum(F(A[k]['reads']) for k in ok)/1e3,sum(F(A[k]['warm_reads'] or 0) for k in ok)/1e3))
S=collections.defaultdict(lambda:[0]*5)
for k in ks:
    s=S[k[0]]; s[0]+=1
    for i,A in enumerate(al): s[i+1]+=t(A[k])
for n,s in sorted(S.items()): print('%-16s n %3d on %7.1f %7.1f off %7.1f %7.1f'%(n,*s))
on=lambda k:min(t(x[k]) for x in I); off=lambda k:min(t(x[k]) for x in O)
print('best of two: on %.1f off %.1f'%(sum(map(on,ks)),sum(map(off,ks))))
fa=[k for k in ks if max(t(x[k]) for x in I)<.8*min(t(x[k]) for x in O) and off(k)-on(k)>.2]
sl=[k for k in ks if max(t(x[k]) for x in O)<.8*min(t(x[k]) for x in I) and on(k)-off(k)>.2]
print('clear faster on',len(fa),'%.1f'%sum(on(k)-off(k) for k in fa),'clear slower on',len(sl),'%.1f'%sum(on(k)-off(k) for k in sl))
for k in sorted(ks,key=lambda k:on(k)-off(k)):
    if abs(on(k)-off(k))>.4: print('%-15s %-16s on %5.1f %5.1f off %5.1f %5.1f | fetch %6.2f %6.2f M reads %6.0f %6.0f K'%(*k,*[t(x[k]) for x in al],*[F(x[k]['fetches'] or 0)/1e6 for x in(I[1],O[1])],*[F(x[k]['reads'] or 0)/1e3 for x in(I[1],O[1])]))
X=('job_light_051','job_light_052'); kk=[k for k in ks if k[1] not in X]
print('without 051/052:',*['%.1f'%sum(t(x[k]) for k in kk) for x in al],'best on %.1f off %.1f'%(sum(map(on,kk)),sum(map(off,kk))))
ok=[k for k in kk if all(x[k]['status']=='ok' for x in al)]
print(len(ok),'fetch on %.1f off %.1f reads on %.0fK off %.0fK'%(sum(F(I[1][k]['fetches']) for k in ok)/1e6,sum(F(O[1][k]['fetches']) for k in ok)/1e6,sum(F(I[1][k]['reads']) for k in ok)/1e3,sum(F(O[1][k]['reads']) for k in ok)/1e3))
b=R('full_B9_r1'); print('B9 night on these',sum(t(b[k]) for k in ks),'051+052',sum(t(b[('job-light',q)]) for q in X))
