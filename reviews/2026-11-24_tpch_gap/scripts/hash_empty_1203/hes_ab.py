"""hes_ab.py <dir with the results of hes.cmd> [<tpchgap_pg_times.csv>]
The two builds of the job hes.cmd one next to the other: sjr (before) and hes (a hash join ends on an empty hashed
side and may read the hashed sides first).
1. hes_ab_<build>_r<round>.csv - DSB, the templates 023, 027 spj, 054, 059 and the control queries: the median of
   every round.
2. hes_tpch_<build>_r<round>.csv - the 19 fast queries of TPC-H.
Prints the medians of the rounds, the ratio of the medians, the queries with a changed plan and the checksums
that differ between the builds."""
import csv
import glob
import os
import re
import statistics
import sys

csv.field_size_limit(10**9)
d = sys.argv[1]
pgfile = sys.argv[2] if len(sys.argv) > 2 else None
BUILDS = ('sjr', 'hes')
OLD, NEW = BUILDS


def load(path):
    acc, plans = {}, {}
    for r in csv.DictReader(open(path, encoding='utf-8', errors='replace')):
        if r['kind'] == 'prepare':
            plans[r['qid']] = ' '.join(r['plan'].split())
        if r['kind'] == 'measured':
            acc.setdefault(r['qid'], []).append(r)
    out = {}
    for q, rows in acc.items():
        ok = [float(r['exec_ms']) / 1000 for r in rows if r['status'] == 'ok']
        out[q] = dict(s=statistics.median(ok) if ok else None,
                      status='ok' if ok else '/'.join(sorted({r['status'] for r in rows})),
                      sums={(r['checksum'], r['rows']) for r in rows if r['status'] == 'ok'}, plan=plans.get(q, ''))
    return out


def part(pattern, title):
    data = {b: {} for b in BUILDS}      # build -> qid -> [per round dict]
    for path in sorted(glob.glob(os.path.join(d, pattern))):
        m = re.search(r'_(sjr|hes)_r(\d)', os.path.basename(path))
        for q, v in load(path).items():
            data[m.group(1)].setdefault(q, []).append(v)
    print('== %s' % title)
    print('%-18s %-26s %-26s %7s  %s' % ('query', 'before, s (rounds)', 'after, s (rounds)', 'ratio', 'notes'))
    tot = {b: 0.0 for b in BUILDS}
    res = {}
    for q in sorted(set(data[OLD]) | set(data[NEW])):
        cell, med, notes = {}, {}, []
        for b in BUILDS:
            rounds = data[b].get(q, [])
            vals = [v['s'] for v in rounds if v['s'] is not None]
            cell[b] = ' '.join('%.2f' % x for x in vals) if vals else '/'.join(sorted({v['status'] for v in rounds}))
            med[b] = statistics.median(vals) if vals else None
        po = {v['plan'] for v in data[OLD].get(q, [])}
        pn = {v['plan'] for v in data[NEW].get(q, [])}
        if po != pn:
            notes.append('PLAN')
        so = set().union(*[v['sums'] for v in data[OLD].get(q, [])] or [set()])
        sn = set().union(*[v['sums'] for v in data[NEW].get(q, [])] or [set()])
        if so and sn and so != sn:
            notes.append('CHECKSUM DIFFERS')
        ratio = '%.2f' % (med[NEW] / max(med[OLD], 0.0005)) if med[OLD] is not None and med[NEW] is not None else '-'
        if med[OLD] is not None and med[NEW] is not None:
            tot[OLD] += med[OLD]
            tot[NEW] += med[NEW]
        res[q] = med
        print('%-18s %-26s %-26s %7s  %s' % (q, cell[OLD], cell[NEW], ratio, ' '.join(notes)))
    print('sum of the medians (queries measured on both): before %.2f s, after %.2f s' % (tot[OLD], tot[NEW]))
    return res


part('hes_ab_*.csv', 'DSB SF1, suite dsb-s1: the templates 023, 027 spj, 054, 059 and the control queries')
tp = part('hes_tpch_*.csv', 'TPC-H SF1')

if pgfile and tp:
    acc = {}
    for r in csv.DictReader(open(pgfile, encoding='utf-8')):
        if r['ms'] and not r['error']:
            acc.setdefault((r['qid'], r['mode']), []).append(float(r['ms']) / 1000)
    modes = sorted({m for _, m in acc})
    print('== TPC-H, PostgreSQL (modes: %s)' % ', '.join(modes))
    for q in sorted(tp):
        print('%-18s %s' % (q, '  '.join('%s=%.2f' % (m, statistics.median(acc[(q, m)])) for m in modes if (q, m) in acc)))
