import json,re,collections,sys
def load(a):
    d={}
    for g in ('cat','ss'):
        for l in open('plans/plans_%s_%s.jsonl'%(a,g),encoding='utf-8'):
            r=json.loads(l); d[r['suite'],r['q']]=r
    return d
def norm(p): return re.sub(r'[ \t]+\n','\n',re.sub(r'\s*\((rows|cost)=[^)]*\)','',p or ''))+'\n'
if __name__=='__main__':
    P,B,N=load('P5'),load('B5'),load('B9')
    n=lambda r:norm(r['dplan']) if 'dplan' in r else 'ERR '+r['error']
    T=collections.defaultdict(lambda:[0]*8)
    changed=[]
    for k in P:
        t=T[k[0]]; t[0]+=1
        a,b,c=n(P[k]),n(B[k]),n(N[k])
        t[1]+=a!=b; t[2]+=b!=c; t[3]+=a!=c
        t[4]+=P[k].get('plan')!=N[k].get('plan')
        t[5]+=P[k]['ms']; t[6]+=B[k]['ms']; t[7]+=N[k]['ms']
        if a!=c: changed.append(k)
    print('%-19s %6s %7s %7s %7s %7s %9s %9s %9s'%('suite','n','P5-B5','B5-B9','P5-B9','legacy','prepP5s','prepB5s','prepB9s'))
    for s,t in T.items(): print('%-19s %6d %7d %7d %7d %7d %9.1f %9.1f %9.1f'%(s,*t[:5],*[x/1000 for x in t[5:]]))
    json.dump(changed,open('changed.json','w'))
