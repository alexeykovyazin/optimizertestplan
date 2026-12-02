"""sqg_table.py <dsb_table.csv> <new dir> [<out csv>] - the full DSB run of the build with the cache of the
sub-query results against PostgreSQL and against the build before it (the columns pg_s and fb_s of dsb_table.csv)."""
import csv, math, os, re, statistics, sys
csv.field_size_limit(10**9)
table, new_dir = sys.argv[1:3]
N = {}
for suite in ('dsb-s1', 'dsb-s2'):
    acc = {}
    for r in csv.DictReader(open(os.path.join(new_dir, 'sqg_fb_%s.csv' % suite), encoding='utf-8', errors='replace')):
        if r['kind'] == 'measured' and r['status'] == 'ok':
            acc.setdefault(r['qid'], []).append(float(r['exec_ms']) / 1000)
    for q, v in acc.items():
        N[(suite, q)] = statistics.median(v)
rows = list(csv.DictReader(open(table, encoding='utf-8')))
T = {}
out = []
for r in rows:
    k = (r['suite'], r['query'])
    pg = float(r['pg_s']) if r['pg_s'] else None
    old = float(r['fb_s']) if r['fb_s'] else None
    new = N.get(k)
    out.append([r['suite'], r['query'], r['pg_s'], r['fb_s'], '%.3f' % new if new is not None else ''])
    t = re.sub(r'_\d\d$', '', r['query']).replace('dsb_', '')
    d = T.setdefault(t, dict(n=0, pg=0.0, old=0.0, new=0.0, oldto=0, pgto=0))
    d['n'] += 1
    d['pg'] += pg or 0; d['old'] += old or 0; d['new'] += new or 0
    d['oldto'] += old is None; d['pgto'] += pg is None
if len(sys.argv) > 3:
    w = csv.writer(open(sys.argv[3], 'w', newline='', encoding='utf-8'))
    w.writerow(['suite', 'query', 'pg_s', 'fb_before_s', 'fb_now_s'])
    w.writerows(out)
print('queries %d, measured now %d' % (len(rows), len(N)))
both = [(float(r['pg_s']), N[(r['suite'], r['query'])]) for r in rows if r['pg_s'] and (r['suite'], r['query']) in N]
print('measured on both (pg, fb now): %d; pg %.1f s, fb now %.1f s' % (len(both), sum(a for a, b in both), sum(b for a, b in both)))
ratios = [b / max(a, 0.001) for a, b in both]
print('median ratio fb/pg %.2f, geometric mean %.2f' % (statistics.median(ratios), math.exp(sum(math.log(x) for x in ratios) / len(ratios))))
no92 = [(float(r['pg_s']), N[(r['suite'], r['query'])]) for r in rows if r['pg_s'] and (r['suite'], r['query']) in N and '_092_' not in r['query']]
print('without 092: %d; pg %.1f s, fb now %.1f s' % (len(no92), sum(a for a, b in no92), sum(b for a, b in no92)))
old3 = [(float(r['pg_s']), float(r['fb_s']), N[(r['suite'], r['query'])]) for r in rows if r['pg_s'] and r['fb_s'] and (r['suite'], r['query']) in N]
print('the 443 queries of the old comparison: %d; pg %.1f, fb before %.1f, fb now %.1f' % (len(old3), sum(a for a, b, c in old3), sum(b for a, b, c in old3), sum(c for a, b, c in old3)))
o92 = [x for x, r in zip(old3, [r for r in rows if r['pg_s'] and r['fb_s'] and (r['suite'], r['query']) in N]) if '_092_' not in r['query']]
print('   without 092: %d; pg %.1f, fb before %.1f, fb now %.1f' % (len(o92), sum(a for a, b, c in o92), sum(b for a, b, c in o92), sum(c for a, b, c in o92)))
print('| template | queries | postgresql, s | firebird before, s | firebird now, s |')
for t in ('001', '081', '032', '092', '030', '094', '023', '054', '064'):
    d = T[t]
    print('| %s | %d | %s%.1f | %s%.1f | %.1f |' % (t, d['n'], '>' if d['pgto'] else '', d['pg'] + 300 * d['pgto'], '>' if d['oldto'] else '', d['old'] + 120 * d['oldto'], d['new']))
slower = sum(1 for a, b in both if b / max(a, 0.001) >= 5)
print('fb now slower than pg 5 times or more: %d queries; 20 times or more: %d' % (slower, sum(1 for a, b in both if b / max(a, 0.001) >= 20)))
