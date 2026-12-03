"""scm_table.py <ujp_table.csv> <new dir> [<out csv>] - the full DSB run of the build with the new cache of the
results of a sub-query (scm_fb_<suite>.csv) against PostgreSQL and against the build before it (the columns pg_s
and fb_union_pushdown_s of ujp_table.csv)."""
import csv, math, os, re, statistics, sys
csv.field_size_limit(10**9)
table, new_dir = sys.argv[1:3]
N = {}
for suite in ('dsb-s1', 'dsb-s2'):
    acc = {}
    for r in csv.DictReader(open(os.path.join(new_dir, 'scm_fb_%s.csv' % suite), encoding='utf-8', errors='replace')):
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
    old = float(r['fb_union_pushdown_s']) if r['fb_union_pushdown_s'] else None
    new = N.get(k)
    out.append([r['suite'], r['query'], r['pg_s'], r['fb_hash_edges_s'], r['fb_subquery_cache_s'], r['fb_semi_join_s'], r['fb_hash_empty_s'], r['fb_union_pushdown_s'], '%.3f' % new if new is not None else ''])
    t = re.sub(r'_\d\d$', '', r['query']).replace('dsb_', '')
    d = T.setdefault(t, dict(n=0, pg=0.0, old=0.0, new=0.0, oldto=0, pgto=0, newto=0))
    d['n'] += 1
    d['pg'] += pg or 0; d['old'] += old or 0; d['new'] += new or 0
    d['oldto'] += old is None; d['pgto'] += pg is None; d['newto'] += new is None
if len(sys.argv) > 3:
    w = csv.writer(open(sys.argv[3], 'w', newline='', encoding='utf-8'))
    w.writerow(['suite', 'query', 'pg_s', 'fb_hash_edges_s', 'fb_subquery_cache_s', 'fb_semi_join_s', 'fb_hash_empty_s', 'fb_union_pushdown_s', 'fb_subquery_memory_s'])
    w.writerows(out)
print('queries %d, measured now %d' % (len(rows), len(N)))
both = [(float(r['pg_s']), N[(r['suite'], r['query'])], r) for r in rows if r['pg_s'] and (r['suite'], r['query']) in N]
print('measured on both (pg, fb now): %d; pg %.1f s, fb now %.1f s' % (len(both), sum(a for a, b, r in both), sum(b for a, b, r in both)))
ratios = [b / max(a, 0.001) for a, b, r in both]
print('median ratio fb/pg %.2f, geometric mean %.2f' % (statistics.median(ratios), math.exp(sum(math.log(x) for x in ratios) / len(ratios))))
rest = [(a, b) for a, b, r in both if not re.search(r'_(032|081|092)_', r['query'])]
print('without 032, 081, 092: %d; pg %.1f s, fb now %.1f s' % (len(rest), sum(a for a, b in rest), sum(b for a, b in rest)))
three = [(float(r['pg_s']), float(r['fb_union_pushdown_s']), N[(r['suite'], r['query'])], r) for r in rows
         if r['pg_s'] and r['fb_union_pushdown_s'] and (r['suite'], r['query']) in N]
print('measured in the three runs: %d; pg %.1f, fb before %.1f, fb now %.1f' % (
    len(three), sum(x[0] for x in three), sum(x[1] for x in three), sum(x[2] for x in three)))
r0 = [x[1] / max(x[0], 0.001) for x in three]
print('   before: median ratio fb/pg %.2f, geometric mean %.2f' % (statistics.median(r0), math.exp(sum(math.log(x) for x in r0) / len(r0))))
print('| template | queries | postgresql, s | firebird before, s | firebird now, s |')
for t in ('054', '023', '059', '027_spj', '064', '075', '100', '094', '001', '081', '032', '092'):
    if t not in T:
        continue
    d = T[t]
    print('| %s | %d | %s%.1f | %s%.1f | %s%.1f |' % (t, d['n'], '>' if d['pgto'] else '', d['pg'] + 300 * d['pgto'],
          '>' if d['oldto'] else '', d['old'] + 120 * d['oldto'], '>' if d['newto'] else '', d['new'] + 120 * d['newto']))
classes = [('fb faster 2 times or more', 0, 0.5), ('faster 1.25-2 times', 0.5, 0.8), ('about equal (0.8-1.25)', 0.8, 1.25),
           ('slower 1.25-2 times', 1.25, 2), ('slower 2-5 times', 2, 5), ('slower 5-20 times', 5, 20),
           ('slower 20 times or more', 20, 1e30)]
print('| class | queries | postgresql, s | firebird, s |')
for name, lo, hi in classes:
    sel = [(a, b) for a, b, r in both if lo <= b / max(a, 0.001) < hi]
    print('| %s | %d | %.0f | %.0f |' % (name, len(sel), sum(a for a, b in sel), sum(b for a, b in sel)))
worst = {}
for a, b, r in both:
    if b / max(a, 0.001) >= 5:
        t = re.sub(r'_\d\d$', '', r['query']).replace('dsb_', '')
        w = worst.setdefault(t, [0, 0.0, 0.0])
        w[0] += 1; w[1] += a; w[2] += b
print('slower than pg 5 times or more, by template (queries, pg s, fb s):')
for t, w in sorted(worst.items(), key=lambda x: -(x[1][2] - x[1][1])):
    print('   %-10s %2d  %7.2f  %7.2f' % (t, w[0], w[1], w[2]))
