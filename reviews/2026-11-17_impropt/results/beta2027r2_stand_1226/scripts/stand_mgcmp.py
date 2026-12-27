"""Margin 2 % against count cache only (back to back), with the night beta and the full prototype run as reference."""
import csv,collections
csv.field_size_limit(10**8)
R=lambda f:{(r['suite'],r['q']):r for r in csv.DictReader(open('out/%s_r1.csv'%f,encoding='utf-8',newline=''))}
C,M,B,K=R('mg_r_CACHE'),R('mg_r_MARGIN'),R('full_B9'),R('full_r_RISK')
t=lambda r: float(r['ms'])/1e3 if r['status']=='ok' else 60.
f=lambda r: float(r['fetches'] or 0)/1e6 if r['status']=='ok' else float('nan')
bad=[k for k in C if C[k]['status']==M[k]['status']=='ok' and C[k]['sum9']!=M[k]['sum9']]
bb=[k for k in C if B[k]['status']==M[k]['status']=='ok' and B[k]['sum9']!=M[k]['sum9']]
print('n',len(C),'diff cache/margin',bad,'diff beta/margin',bb)
for n,A in(('B9 full',B),('r_RISK full',K),('mg cache',C),('mg margin',M)):
    ks=C.keys(); print('%-12s %8.1f s timeouts %s'%(n,sum(t(A[k]) for k in ks),[k[1] for k in ks if A[k]['status']!='ok']))
ok=[k for k in C if all(x[k]['status']=='ok' for x in(B,K,C,M))]
print('common',len(ok),*['%s fetch %.1f reads %.0fK'%(n,sum(f(A[k]) for k in ok),sum(float(A[k]['reads'] or 0) for k in ok)/1e3) for n,A in(('B9',B),('RISK',K),('cache',C),('margin',M))],sep='\n ')
S=collections.defaultdict(lambda:[0]*5)
for k in C:
    s=S[k[0]]; s[0]+=1
    for i,A in enumerate((B,K,C,M)): s[i+1]+=t(A[k])
for n,s in sorted(S.items()): print('%-16s n %3d B9 %7.1f RISK %7.1f cache %7.1f margin %7.1f'%(n,*s))
w=lambda r:(r['fetches'],r['rec_seq'],r['rec_idx'])
def work(k):
    c,m=C[k],M[k]
    if 'ok'!=c['status'] or 'ok'!=m['status']: return c['status']!=m['status']
    a=float(c['rec_seq'] or 0)+float(c['rec_idx'] or 0); b=float(m['rec_seq'] or 0)+float(m['rec_idx'] or 0)
    return abs(a-b)>.001*max(a,b,1) or c['tstats']!=m['tstats']
ch=[k for k in C if work(k)]; sm=[k for k in C if k not in ch]
print('same work',len(sm),'cache %.1f margin %.1f'%(sum(t(C[k]) for k in sm),sum(t(M[k]) for k in sm)),'| other work',len(ch),'cache %.1f margin %.1f'%(sum(t(C[k]) for k in ch),sum(t(M[k]) for k in ch)))
print('%-18s %-18s %7s %7s %7s %7s | fetch M %7s %7s %7s %7s'%('suite','q','B9','RISK','cache','margin','B9','RISK','cache','margin'))
for k in sorted(ch,key=lambda k:t(M[k])-t(C[k])): print('%-18s %-18s %7.1f %7.1f %7.1f %7.1f | %15.2f %7.2f %7.2f %7.2f'%(*k,t(B[k]),t(K[k]),t(C[k]),t(M[k]),f(B[k]),f(K[k]),f(C[k]),f(M[k])))
print('same work, time differs > 1.3x and 1 s')
for k in sm:
    if abs(t(C[k])-t(M[k]))>1 and max(t(C[k]),t(M[k]))>1.3*min(t(C[k]),t(M[k])): print(k,'%.1f %.1f reads %s %s'%(t(C[k]),t(M[k]),C[k]['reads'],M[k]['reads']))
print('== counts')
for nm,A,B_ in(('RISK/B9 full',B,K),('margin/cache',C,M)):
    fa=[k for k in A if t(A[k])-t(B_[k])>.2 and t(B_[k])<.8*t(A[k])]; sl=[k for k in A if t(B_[k])-t(A[k])>.2 and t(B_[k])>1.25*t(A[k])]
    fa=[k for k in fa if nm[0]=='R' or k in ch]; sl=[k for k in sl if nm[0]=='R' or k in ch]
    print(nm,'faster',len(fa),'%.1f'%sum(t(B_[k])-t(A[k]) for k in fa),'slower',len(sl),'%.1f'%sum(t(B_[k])-t(A[k]) for k in sl))
okc=[k for k in ch if C[k]['status']==M[k]['status']=='ok']; print('fetch other work',len(okc),'%.1f %.1f'%(sum(f(C[k]) for k in okc),sum(f(M[k]) for k in okc)),'reads %.0fK %.0fK'%(sum(float(C[k]['reads']) for k in okc)/1e3,sum(float(M[k]['reads']) for k in okc)/1e3))
for k in(('jcch-skew','jcch_skew_08'),('jcch-skew','jcch_skew_05'),('jcch-norm','jcch_norm_05'),('ceb-imdb-regen','ceb_10a_015'),('ceb-imdb-regen','ceb_10a_003'),('job','10c'),('job','25a'),('ceb-imdb-regen','ceb_8a_005')): print(k[1],*['%s %.1f/%s/%s'%(n,t(A[k]),A[k]['fetches'],A[k]['reads']) for n,A in(('B9',B),('RISK',K),('cache',C),('margin',M))])
