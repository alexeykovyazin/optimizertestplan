import glob,os,statistics as st,collections
names={'pb15_x':'r15d','pa15_x':'r15d copy','pr15_x':'r15d rebuilt','pp129_x':'p129','pq129_x':'p129 rebuilt'}
d=collections.defaultdict(list); plans=collections.defaultdict(set); rows=collections.defaultdict(set)
for f in sorted(glob.glob('aa?_p*.txt')):
    tag,root=os.path.basename(f)[:3],os.path.basename(f)[4:-4]
    for l in open(f):
        p=l.split()
        if len(p)>7 and p[1]=='rows':
            ts=[float(x) for x in p[7:]]; d[(p[0],root)].append(min(ts)); plans[p[0]].add(p[5]); rows[p[0]].add((p[2],p[3]))
qs=sorted({q for q,_ in d})
print('query', *[names[r] for r in names], sep=' | ')
for q in qs:
    print(q,*['%.2f (%.2f-%.2f)'%(st.median(d[(q,r)]),min(d[(q,r)]),max(d[(q,r)])) for r in names],sep=' | ')
for q in qs: print(q,'plans',plans[q],'rows',rows[q],'passes',[len(d[(q,r)]) for r in names])
