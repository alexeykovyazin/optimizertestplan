import json,re,sys,collections
def rd(n): return {(d['suite'],d['q']):d['dplan'] for d in map(json.loads,open('out/%s.jsonl'%n,encoding='utf-8'))}
n=lambda s: re.sub(r'\(record length[^)]*\)|\[[^\]]*\]','',s)
a,b=rd(sys.argv[1]),rd(sys.argv[2]); c=[k for k in a if n(a[k])!=n(b[k])]
print('plans changed',len(c),collections.Counter(k[0] for k in c))
if len(sys.argv)>3: json.dump([[k[0],k[1],1] for k in c],open(sys.argv[3],'w'))
