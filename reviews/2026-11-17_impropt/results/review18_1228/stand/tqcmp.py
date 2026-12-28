"""TPC-H: beta 281dcd3ea7 (n) against beta + v5.0-impr-opt + corrections (c), with IndexOnlyScan (DUSI) and without (DUS).
Best and median of the second runs, counters of the second run (warm)."""
import csv,glob,re,statistics as st,collections
csv.field_size_limit(10**8); D=collections.defaultdict(list)
for f in sorted(glob.glob('out/tq_*_r*.csv')):
    for r in csv.DictReader(open(f,encoding='utf-8',newline='')): D[(r['arm'],r['q'])].append(r)
A=['nDUSI','cDUSI','nDUS','cDUS']; Q=sorted({k[1] for k in D})
print('rounds',{a:sorted({len(D[(a,q)]) for q in Q}) for a in A},'not ok',[(k,r['status']) for k in D for r in D[k] if r['status']!='ok'][:5])
print('results equal',all(len({(r['rows'],r['sum9']) for a in A for r in D[(a,q)]})==1 for q in Q))
b=lambda a,q:min(float(r['ms']) for r in D[(a,q)]); m=lambda a,q:st.median(float(r['ms']) for r in D[(a,q)])
c=lambda a,q,k:int(D[(a,q)][-1][k] or 0)
print('%-8s'%'q',*['%8s'%a for a in A],'| median',*['%8s'%a for a in A],'| fetches K',*A)
for q in Q: print('%-8s'%q,*['%8.0f'%b(a,q) for a in A],'|       ',*['%8.0f'%m(a,q) for a in A],'|',*['%8.0f'%(c(a,q,'fetches')/1e3) for a in A],'<<' if b('cDUSI',q)/b('nDUSI',q)>1.1 or b('cDUSI',q)/b('nDUSI',q)<.9 or b('cDUS',q)/b('nDUS',q)>1.1 or b('cDUS',q)/b('nDUS',q)<.9 else '')
print('sum best  ',*['%8.1f'%(sum(b(a,q) for q in Q)/1e3) for a in A]); print('sum median',*['%8.1f'%(sum(m(a,q) for q in Q)/1e3) for a in A])
print('per round ',{a:[round(sum(float(D[(a,q)][i]['ms']) for q in Q)/1e3,1) for i in range(len(D[(a,Q[0])]))] for a in A})
for k in('fetches','reads','writes','marks'): print(k,{a:sum(c(a,q,k) for q in Q) for a in A})
