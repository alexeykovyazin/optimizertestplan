"""cmp4.py <prefix> <armA> <armB> [round]: time, fetches, reads, writes, marks, record reads per suite and per query.
The last run of the query on each arm; reads also for the first (cold) run."""
import csv,sys,collections
csv.field_size_limit(10**8)
pre,A,B=sys.argv[1:4]; rnd=sys.argv[4] if len(sys.argv)>4 else '1'
D={}
for a in(A,B):
    for r in csv.DictReader(open('%s_%s_r%s.csv'%(pre,a,rnd),encoding='utf-8',newline='')): D.setdefault((r['suite'],r['q']),{})[a]=r
n=lambda x: float(x) if x not in('',None) else 0.0
def m(r):
    return dict(ms=n(r['ms']),fetch=n(r['fetches']),reads=n(r['reads']),reads1=n(r['warm_reads'] or r['reads']),writes=n(r['writes']),marks=n(r['marks']),rec=n(r['rec_seq'])+n(r['rec_idx']))
S=collections.OrderedDict(); Q=[]
for k,v in D.items():
    if len(v)<2 or any(r['status']!='ok' or r['fetches']=='' for r in v.values()): continue
    a,b=m(v[A]),m(v[B]); s=S.setdefault(k[0],collections.Counter()); s['n']+=1
    for f in a:
        s['a'+f]+=a[f]; s['b'+f]+=b[f]
        if f in('fetch','reads1','rec'): s['less'+f]+=b[f]<.8*a[f]-100; s['more'+f]+=b[f]>1.25*a[f]+100
    Q.append((k,a,b))
def table():
    print('%-19s %5s | %15s | %17s %9s | %15s %9s | %15s | %11s | %11s | %15s'%('suite','n','time s','fetches M','less/more','cold reads K','less/more','last reads K','writes','marks','records M'))
    T=collections.Counter()
    for s in S.values(): T.update(s)
    for s,c in list(S.items())+[('ALL',T)]:
        print('%-19s %5d | %7.1f %7.1f | %8.1f %8.1f %4d/%4d | %7.1f %7.1f %4d/%4d | %7.1f %7.1f | %5d %5d | %5d %5d | %7.1f %7.1f'%(s,c['n'],c['ams']/1e3,c['bms']/1e3,c['afetch']/1e6,c['bfetch']/1e6,c['lessfetch'],c['morefetch'],c['areads1']/1e3,c['breads1']/1e3,c['lessreads1'],c['morereads1'],c['areads']/1e3,c['breads']/1e3,c['awrites'],c['bwrites'],c['amarks'],c['bmarks'],c['arec']/1e6,c['brec']/1e6))
if __name__=='__main__':
    table()
    if len(sys.argv)>5:
        Q.sort(key=lambda x:x[1]['fetch']-x[2]['fetch'])
        for k,a,b in Q[:int(sys.argv[5])]: print('%-19s %-16s time %7.2f -> %7.2f  fetch %7.2fM -> %7.2fM  cold reads %6.1fK -> %6.1fK  rec %6.2fM -> %6.2fM'%(*k,a['ms']/1e3,b['ms']/1e3,a['fetch']/1e6,b['fetch']/1e6,a['reads1']/1e3,b['reads1']/1e3,a['rec']/1e6,b['rec']/1e6))
