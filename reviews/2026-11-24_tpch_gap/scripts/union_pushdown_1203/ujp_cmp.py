"""ujp_cmp.py <old dir> <new dir> - the full DSB run on the build where a union is read through the indices of its
branches (ujp_fb_<suite>.csv) against the run of the build before it (hes2_fb_<suite>.csv, the hash join with an
empty hashed side).
Prints the sums, the queries whose time changed 1.3 times or more, the checksum and row differences."""
import csv, os, re, statistics, sys
csv.field_size_limit(10**9)
old_dir, new_dir = sys.argv[1:3]


def load(path):
    acc, plans = {}, {}
    for r in csv.DictReader(open(path, encoding='utf-8', errors='replace')):
        if r['kind'] == 'prepare':
            plans[r['qid']] = ' '.join(r['plan'].split())
        if r['kind'] in ('measured', 'warmup'):
            acc.setdefault(r['qid'], []).append(r)
    out = {}
    for q, rows in acc.items():
        ok = [float(r['exec_ms']) / 1000 for r in rows if r['status'] == 'ok' and r['kind'] == 'measured']
        out[q] = dict(s=statistics.median(ok) if ok else None,
                      status='ok' if ok else '/'.join(sorted({r['status'] for r in rows})),
                      sums={r['checksum'] for r in rows if r['status'] == 'ok'},
                      rows=next((r['rows'] for r in rows if r['status'] == 'ok'), ''), plan=plans.get(q, ''))
    return out


for suite in ('dsb-s1', 'dsb-s2'):
    po, pn = os.path.join(old_dir, 'hes2_fb_%s.csv' % suite), os.path.join(new_dir, 'ujp_fb_%s.csv' % suite)
    if not os.path.exists(pn):
        print(suite, 'no new file'); continue
    O, N = load(po), load(pn)
    both = [q for q in sorted(O) if q in N and O[q]['s'] is not None and N[q]['s'] is not None]
    print('== %s: queries old %d new %d; measured old %d new %d; on both %d' % (
        suite, len(O), len(N), sum(1 for v in O.values() if v['s'] is not None),
        sum(1 for v in N.values() if v['s'] is not None), len(both)))
    print('   sum on both: old %.1f s, new %.1f s' % (sum(O[q]['s'] for q in both), sum(N[q]['s'] for q in both)))
    newly = [q for q in sorted(N) if N[q]['s'] is not None and (q not in O or O[q]['s'] is None)]
    print('   measured now, not before: %d, sum %.1f s: %s' % (len(newly), sum(N[q]['s'] for q in newly),
          ' '.join('%s=%.2f' % (q.replace('dsb_', ''), N[q]['s']) for q in newly)))
    lost = [q for q in sorted(O) if O[q]['s'] is not None and (q not in N or N[q]['s'] is None)]
    print('   measured before, not now: %s' % [(q, N.get(q, {}).get('status')) for q in lost])
    bad = [q for q in sorted(N) if N[q]['s'] is None]
    print('   not measured now: %s' % [(q, N[q]['status']) for q in bad])
    diff = [q for q in both if O[q]['sums'] != N[q]['sums'] or O[q]['rows'] != N[q]['rows']]
    print('   checksum or rows differ: %d %s' % (len(diff), diff[:20]))
    pl = [q for q in both if O[q]['plan'] != N[q]['plan']]
    tm = {}
    for q in pl:
        tm.setdefault(re.sub(r'_\d\d$', '', q), []).append(q)
    print('   plan text differs: %d queries, templates: %s' % (len(pl), ' '.join('%s(%d)' % (t.replace('dsb_', ''), len(v)) for t, v in sorted(tm.items()))))
    ch = [(N[q]['s'] / max(O[q]['s'], 0.001), q) for q in both if max(O[q]['s'], N[q]['s']) >= 0.05]
    print('   faster 1.3 times or more:')
    for r, q in sorted(ch):
        if r <= 1 / 1.3:
            print('      %-18s %8.3f -> %8.3f  x%.2f %s' % (q, O[q]['s'], N[q]['s'], r, 'PLAN' if q in pl else ''))
    print('   slower 1.3 times or more:')
    for r, q in sorted(ch, reverse=True):
        if r >= 1.3:
            print('      %-18s %8.3f -> %8.3f  x%.2f %s' % (q, O[q]['s'], N[q]['s'], r, 'PLAN' if q in pl else ''))
