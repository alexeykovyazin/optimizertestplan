import json, re, collections, sys
def load(p):
    m = {}
    for l in open(p, encoding='utf-8'):
        r = json.loads(l)
        m[r['query']] = r
    return m
def norm(p):
    return re.sub(r'\((rows|cost)=[^)]*\)', '', p or '')
res = {}
for s in ('te', 'sj', 'all'):
    a, b = load('g2_%s.jsonl' % s), load('h2_%s.jsonl' % s)
    ok_a = sum(1 for r in a.values() if r['ok']); ok_b = sum(1 for r in b.values() if r['ok'])
    errs = collections.Counter((r['error'] or '').replace('\n', ' ')[:70] for r in b.values() if not r['ok'])
    diff = sorted((q for q in a if a[q]['ok'] and b[q]['ok'] and norm(a[q]['plan']) != norm(b[q]['plan'])), key=lambda f: int(f.split('.')[0]))
    okdiff = [q for q in a if a[q]['ok'] != b[q]['ok']]
    semi = sum(1 for r in b.values() if r['ok'] and '(semi)' in r['plan'])
    nls = sum(1 for r in b.values() if r['ok'] and 'Nested Loop Join (semi)' in r['plan'])
    print(s, 'queries', len(a), 'ok before/after', ok_a, ok_b, 'ok differs', len(okdiff), '| semi-join plans', semi, 'NL semi', nls, '| plan differs', len(diff))
    print('   ', diff[:40])
    res[s] = diff
    if s == 'te':
        for e, n in errs.most_common(6): print('    err', n, e)
json.dump(res, open('changed.json', 'w'))
