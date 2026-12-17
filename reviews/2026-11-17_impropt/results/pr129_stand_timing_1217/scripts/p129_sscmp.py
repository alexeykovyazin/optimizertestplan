"""p129_sscmp.py <base.txt> <new.txt>: SQLStorm A/B of ab6_stand2.py - per query the best of 3 runs on each build,
the ratio new/base, the row count and the hash of the rows; the queries with a ratio out of 0.8-1.25 and over 0.5 s."""
import re, sys
def load(p):
    d = {}
    for line in open(p, encoding='utf-8', errors='replace'):
        m = re.match(r'(\S+\.sql) rows (-?\d+) (.*?) plan (\S*) times (.*)$', line.strip())
        if m:
            ts = [float(x) for x in m.group(5).split()]
            d[m.group(1)] = dict(rows=int(m.group(2)), h=m.group(3), plan=m.group(4), best=min(ts) if ts else None, n=len(ts))
        elif ' PREPARE ' in line:
            d[line.split()[0]] = dict(rows=None, h='PREPARE', plan='', best=None, n=0)
    return d
a, b = load(sys.argv[1]), load(sys.argv[2])
qs = [q for q in a if q in b]
sa = sb = 0.0; slow = []; fast = []; diff = []; plan = []; tout = 0
for q in qs:
    x, y = a[q], b[q]
    if x['plan'] != y['plan']: plan.append(q)
    if (x['rows'], x['h']) != (y['rows'], y['h']) and x['rows'] != -1 and y['rows'] != -1: diff.append(q)
    if x['rows'] == -1 or y['rows'] == -1: tout += 1
    if x['best'] is None or y['best'] is None: continue
    sa += x['best']; sb += y['best']
    if max(x['best'], y['best']) > 0.5:
        r = y['best'] / x['best'] if x['best'] else 9
        if r > 1.25: slow.append((q, x['best'], y['best']))
        if r < 0.8: fast.append((q, x['best'], y['best']))
print('queries %d (base %d, new %d), plan differs %d %s' % (len(qs), len(a), len(b), len(plan), plan[:20]))
print('sum of best times: base %.1f s, new %.1f s, ratio %.3f' % (sa, sb, sb / sa if sa else 0))
print('result differs %d %s; error or timeout on one or both builds %d' % (len(diff), diff[:20], tout))
print('slower >1.25x (>0.5 s): %d %s' % (len(slow), ['%s %.2f->%.2f' % s for s in slow[:20]]))
print('faster <0.8x (>0.5 s): %d %s' % (len(fast), ['%s %.2f->%.2f' % s for s in fast[:20]]))
for q in plan:
    print('plan changed:', q, a[q], b[q])
