import csv, re, sys, collections
csv.field_size_limit(10**8)
def load(d, s):
    m = {}
    for r in csv.DictReader(open('%s/rvy1_prep_%s.csv' % (d, s), encoding='utf-8', newline='')):
        m[r['suite'] + '/' + r['qid']] = (r['status'], re.sub(r'\((rows|cost)=[^)]*\)', '', r['dplan']))
    return m
for s in ('off', 'te', 'sj', 'all'):
    a, b = load('../rx/yres', s), load(sys.argv[1], s)
    diff = sorted(q for q in a if a[q][1] != b.get(q, ('', ''))[1])
    bad = [q for q in b if b[q][0] != 'ok']
    t = collections.Counter(re.sub(r'_\d\d$', '', q.split('/')[1]) for q in diff)
    print(s, 'queries', len(b), 'plan differs from the tip', len(diff), dict(t), 'not ok', len(bad))
