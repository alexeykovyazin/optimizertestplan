"""Repeats on the stand: nabcmp.py <tag> <arm> <arm> ...; two runs per arm if they exist, best of the runs."""
import csv,sys,os,collections
csv.field_size_limit(10**8); F=lambda v:float(v or 0)
R=lambda f:{(r['suite'],r['q']):r for r in csv.DictReader(open(f,encoding='utf-8',newline=''))}
tag,arms=sys.argv[1],sys.argv[2:]; A={a:[R('out/%s_%s_r%d.csv'%(tag,a,i)) for i in(1,2) if os.path.exists('out/%s_%s_r%d.csv'%(tag,a,i))] for a in arms}
t=lambda r,c='ms':F(r[c])/1e3 if r['status']=='ok' else 60.
ks=[k for k in A[arms[0]][0] if all(k in x for v in A.values() for x in v)]; print(tag,len(ks),'different results',[k for k in ks if len({x[k]['sum9'] for v in A.values() for x in v if x[k]['status']=='ok'})>1])
b=lambda a,k:min(t(x[k]) for x in A[a])
for a,v in A.items():
    for i,x in enumerate(v): print('%-6s r%d second %.1f first %.1f | fetch %.1fM reads %.0fK first reads %.0fK timeouts %d'%(a,i+1,sum(t(x[k]) for k in ks),sum(t(x[k],'warm_ms') for k in ks),sum(F(x[k]['fetches']) for k in ks)/1e6,sum(F(x[k]['reads']) for k in ks)/1e3,sum(F(x[k]['warm_reads']) for k in ks)/1e3,sum(x[k]['status']!='ok' for k in ks)))
print('best:',{a:round(sum(b(a,k) for k in ks),1) for a in arms})
S=collections.OrderedDict()
for k in ks:
    for i,a in enumerate(arms): S.setdefault(k[0],[0]*(len(arms)+1))[i+1]+=b(a,k)
    S[k[0]][0]+=1
for s,v in S.items(): print('  %-15s n %3d '%(s,v[0]),' '.join('%s %.1f'%(a,x) for a,x in zip(arms,v[1:])))
a,o=arms[0],arms[1]; al=lambda a,k:[t(x[k]) for x in A[a]]
fa=[k for k in ks if max(al(a,k))<.8*min(al(o,k)) and b(o,k)-b(a,k)>.2]; sl=[k for k in ks if max(al(o,k))<.8*min(al(a,k)) and b(a,k)-b(o,k)>.2]
print('%s against %s: clear faster %d %.1f s, clear slower %d %.1f s'%(a,o,len(fa),sum(b(a,k)-b(o,k) for k in fa),len(sl),sum(b(a,k)-b(o,k) for k in sl)))
for k in sorted(ks,key=lambda k:b(a,k)-b(o,k)):
    if abs(b(a,k)-b(o,k))>.4: print('  %-14s %-15s'%k,' | '.join('%s %s f %.2fM r %.0fK'%(x,' '.join('%.1f'%v for v in al(x,k)),F(A[x][-1][k]['fetches'])/1e6,F(A[x][-1][k]['reads'])/1e3) for x in arms))
