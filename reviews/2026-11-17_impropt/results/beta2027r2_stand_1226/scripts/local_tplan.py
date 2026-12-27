"""tplan.py <trace log> <suite> <q> [skip]: last executed plan and statistics of the query in the raw trace log."""
import sys,re
t=open(sys.argv[1],encoding='utf-8',errors='replace').read().replace('\r','')
s=' '.join(open('queries/%s/%s.sql'%(sys.argv[2],sys.argv[3]),encoding='utf-8').read().split()).rstrip(';').strip()
R=[r for r in re.split(r'\n(?=\d{4}-\d\d-\d\dT[\d:.]+ \()',t) if s in ' '.join(r.split())]
for r in R[-1:]:
    r=re.sub(r'Table "([^"]+)" as "([^"]+)"',r'\1 \2',r[r.index('^^^'):]); r=re.sub(r'\(record length: \d+\) |keys: 1, total key length: \d+,? ?','',r)
    print(len(R),'runs'); print('\n'.join(l[:150] for l in r.split('\n') if l.strip() and 'Bitmap' not in l and '***' not in l and '^^^' not in l))
