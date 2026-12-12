import csv, re, collections, json
csv.field_size_limit(10**9)
def load(b, s):
    m = {}
    for r in csv.DictReader(open('yres5/rz5_%s_%s.csv' % (b, s), encoding='utf-8', newline='')):
        m[r['suite'] + '/' + r['qid']] = (r['status'], re.sub(r'\((rows|cost)=[^)]*\)', '', r['dplan']), r['error'][:80])
    return m
off = load('g2', 'off')
res = {}
for s in ('off', 'te', 'sj', 'all'):
    a, b = load('g2', s), load('n3', s)
    d = sorted(q for q in a if a[q][1] != b.get(q, ('', ''))[1])
    st = sorted(q for q in a if a[q][0] != b[q][0])
    bad = collections.Counter(v[0] for v in b.values())
    sw = collections.Counter(q.split('/')[0] for q in b if b[q][1] != off[q][1])
    print(s, 'queries', len(b), dict(collections.Counter(q.split('/')[0] for q in b)))
    print('   status after', dict(bad), '| status differs before/after', len(st), st[:5])
    print('   plan differs before/after', len(d), dict(collections.Counter(q.split('/')[0] for q in d)), d[:8])
    print('   plan differs from off (after)', dict(sw))
    res[s] = d
json.dump(res, open('changed5.json', 'w'))
