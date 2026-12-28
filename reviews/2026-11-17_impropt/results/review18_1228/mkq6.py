"""q6.json: aggregates over joins with counted sides, a condition on the grouping columns from above. Tables of the probe database are made by 'setup'."""
import json
Q={}
aggs={'cnt':'count(b.id) n1, count(c.id) n2','sum':'sum(b.v) n1, sum(c.v) n2','mix':'count(*) n1, sum(b.v)+0 n2','minmax':'min(b.v) n1, max(c.v) n2','dist':'count(distinct b.v) n1, count(c.id) n2','coal':'coalesce(sum(b.v),0) n1, count(c.id) n2','case':'sum(case when b.v>3 then 1 else 0 end) n1, avg(cast(c.v as double precision)) n2','one':'count(b.id) n1, max(a.w) n2','star':'count(*) n1, count(c.id) n2'}
joins={'ll':'left join rb b on b.k=a.id left join rc c on c.k=a.id','ii':'join rb b on b.k=a.id join rc c on c.k=a.id','li':'join rb b on b.k=a.id left join rc c on c.k=a.id','lf':'left join rb b on b.k=a.id and b.v>2 left join rc c on c.k=a.id and c.v<5','lc':'left join rb b on b.k=a.id left join rc c on c.k=a.id and c.v>a.g'}
conds={'g':'q.g>3','gg':'q.g in (1,2,7)','id':'q.id between 5 and 90','idg':'q.id<150 and q.g<>4','or':'(q.g=1 or q.g=5)','hv':'q.g>3 and q.n1>2','nul':'q.g is not null','eq':'q.id=17','expr':'q.id+q.g>40'}
for an,a in aggs.items():
    for jn,j in joins.items():
        for cn,c in conds.items():
            sub='(select a.id, a.g, %s from ra a %s group by a.id, a.g)'%(a,j)
            Q['P_%s_%s_%s'%(an,jn,cn)]='select q.* from %s q where %s order by q.id'%(sub,c)
            if cn in('g','idg','hv'): Q['J_%s_%s_%s'%(an,jn,cn)]='select d.id, q.g, q.n1, q.n2 from ra d join %s q on q.id=d.id where %s and d.w<8 order by d.id'%(sub,c)
            if cn in('g','eq'): Q['L_%s_%s_%s'%(an,jn,cn)]='select d.id, q.g, q.n1, q.n2 from ra d left join %s q on q.id=d.w and %s order by d.id'%(sub,c)
json.dump(Q,open('D:/claude_work/beta2027r2/r18/q6.json','w')); print(len(Q))
