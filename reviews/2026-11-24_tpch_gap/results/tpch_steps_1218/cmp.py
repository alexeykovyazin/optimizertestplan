import csv, sys, glob, os, statistics as st, collections
csv.field_size_limit(10**9)
# cmp.py <dir> <PostgreSQL tpch_times.csv> <job: tpg18 | tpg19> <new build: tp4 | tp5>
d = sys.argv[1]; pgf = sys.argv[2]; job = sys.argv[3]; new = sys.argv[4]
pg = collections.defaultdict(list)
for r in csv.DictReader(open(pgf, encoding='utf-8')):
    if r['mode'] == 'ser' and r['round'] in ('1', '2', '3') and r['ms']:
        pg[r['qid']].append(float(r['ms']) / 1000)
T = collections.defaultdict(lambda: collections.defaultdict(list)); chk = collections.defaultdict(dict); plan = collections.defaultdict(dict); bad = []
for f in sorted(glob.glob(os.path.join(d, job + '_*.csv'))):
    b = os.path.basename(f)[6:-4].rsplit('_', 2)[0]          # tp0_all / tp4_all / tp4_all_dp
    for r in csv.DictReader(open(f, encoding='utf-8', errors='replace')):
        if r['status'] != 'ok': bad.append((os.path.basename(f), r['qid'], r['kind'], r['status'], (r.get('error') or '')[:80]))
        if r['kind'] == 'prepare': plan[b][r['qid']] = r['plan_hash']
        elif r['exec_ms']:
            T[b][r['qid']].append(float(r['exec_ms']) / 1000)
            chk[b].setdefault(r['qid'], set()).add((r['rows'], r['check'], r['checksum']))
bs = ['tp0_all', new + '_all', new + '_all_dp']
qs = sorted(T['tp0_all'])
kinds = collections.Counter()
print('| q | PG | base | new | new DP | new/PG | plan | check |')
tot = collections.Counter()
for q in qs:
    m = {b: st.median(T[b][q]) if T[b].get(q) else None for b in bs}
    p = st.median(pg[q]) if pg.get(q) else None
    same = 'same' if plan['tp0_all'].get(q) == plan[bs[1]].get(q) else 'CHANGED'
    dp = '' if plan[bs[1]].get(q) == plan[bs[2]].get(q) else ' dp*'
    cs = set().union(*[chk[b].get(q, set()) for b in bs]); ok = 'ok' if len(cs) == 1 else 'DIFF %s' % sorted(cs)
    n = len(T['tp0_all'][q]), len(T[bs[1]][q]), len(T[bs[2]].get(q, []))
    print('| %s | %s | %.2f | %.2f | %s | %s | %s%s | %s %s |' % (q[5:], '%.2f' % p if p else '-', m[bs[0]], m[bs[1]], '%.2f' % m[bs[2]] if m[bs[2]] else '-', '%.2f' % (m[bs[1]] / p) if p else '-', same, dp, ok, n))
    if q not in ('tpch_17', 'tpch_20'):
        for b in bs: tot[b] += m[b] or 0
        tot['pg'] += p or 0
print('SUM 20 (no 17, 20): PG %.1f base %.1f new %.1f newDP %.1f' % (tot['pg'], tot[bs[0]], tot[bs[1]], tot[bs[2]]))
print('bad:', bad[:10])
