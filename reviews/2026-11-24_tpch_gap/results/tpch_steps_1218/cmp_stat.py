"""cmp_stat.py <dir> <job> <base build> <new build>

Compares two builds by the execution statistics that the runner tg_ab4.py takes from a trace session
(utility fbtracemgr, print_perf = true) and writes into the CSV files
<job>_<build>_<config>_<fast|slow>_r<round>.csv: page fetches, page reads, record reads and the record
reads of every table.  Time depends on the load of the machine; fetches and record reads do not.

Output: table 1 - one line per query; table 2 - the tables whose record reads differ between the builds.
"""
import csv, sys, glob, os, statistics as st, collections
csv.field_size_limit(10**9)
d, job, base, new = sys.argv[1:5]
NUM = ('reads', 'fetches', 'writes', 'marks', 'rec_seq', 'rec_idx')


def parse_tables(text):
    out = {}
    for part in (text or '').split(';'):
        if ':' in part:
            n, v = part.split(':')
            s, i = v.split(',')
            out[n] = (int(s[4:]), int(i[4:]))
    return out


T = collections.defaultdict(lambda: collections.defaultdict(list))      # build -> query -> times, s
S = collections.defaultdict(lambda: collections.defaultdict(list))      # build -> query -> statistics of every run
plan = collections.defaultdict(dict)
for f in sorted(glob.glob(os.path.join(d, job + '_*.csv'))):
    b = os.path.basename(f)[len(job) + 1:-4].rsplit('_', 2)[0]           # tp0_all / tp5_all / tp5_all_dp
    for r in csv.DictReader(open(f, encoding='utf-8', errors='replace')):
        if r['kind'] == 'prepare':
            plan[b][r['qid']] = r['plan_hash']
        elif r['kind'] == 'measured' and r['status'] == 'ok' and r.get('fetches'):
            T[b][r['qid']].append(float(r['exec_ms']) / 1000)
            S[b][r['qid']].append(dict({k: int(r[k]) for k in NUM}, tables=parse_tables(r['tstats'])))
B, N, D = base + '_all', new + '_all', new + '_all_dp'


def num(x):
    return '{:,}'.format(x).replace(',', ' ')


def val(b, q, k):
    """value of the last run; '~' marks a value that differs between the rounds"""
    runs = S[b].get(q)
    if not runs:
        return None, ''
    vals = [r[k] if k != 'rec' else r['rec_seq'] + r['rec_idx'] for r in runs]
    return vals[-1], ('' if len(set(vals)) == 1 else '~')


print('| q | time base | time new | fetches base | fetches new | new/base | fetches DP | record reads base | record reads new | page reads base / new | plan |')
print('|---|---|---|---|---|---|---|---|---|---|---|')
tot = collections.Counter()
for q in sorted(S[B]):
    fb, sb = val(B, q, 'fetches'); fn, sn = val(N, q, 'fetches'); fd, sd = val(D, q, 'fetches')
    rb, _ = val(B, q, 'rec'); rn, _ = val(N, q, 'rec')
    pb = st.median(r['reads'] for r in S[B][q]); pn = st.median(r['reads'] for r in S[N][q]) if S[N].get(q) else 0
    same = 'same' if plan[B].get(q) == plan[N].get(q) else 'CHANGED'
    print('| %s | %.2f | %.2f | %s%s | %s%s | %.2f | %s%s | %s | %s | %s / %s | %s |' % (
        q[5:], st.median(T[B][q]), st.median(T[N][q]), num(fb), sb, num(fn), sn, fn / fb,
        num(fd) if fd is not None else '-', sd, num(rb), num(rn), num(int(pb)), num(int(pn)), same))
    if q not in ('tpch_17', 'tpch_20'):
        tot['fb'] += fb; tot['fn'] += fn; tot['fd'] += fd or 0; tot['rb'] += rb; tot['rn'] += rn
        tot['tb'] += st.median(T[B][q]); tot['tn'] += st.median(T[N][q])
print('SUM 20 (no 17, 20): time %.1f -> %.1f s; fetches %s -> %s (%.2f), DP %s; record reads %s -> %s (%.2f)' % (
    tot['tb'], tot['tn'], num(tot['fb']), num(tot['fn']), tot['fn'] / tot['fb'], num(tot['fd']),
    num(tot['rb']), num(tot['rn']), tot['rn'] / tot['rb']))
print()
print('| q | table | sequential base | sequential new | indexed base | indexed new |')
print('|---|---|---|---|---|---|')
for q in sorted(S[B]):
    if not S[N].get(q):
        continue
    tb, tn = S[B][q][-1]['tables'], S[N][q][-1]['tables']
    for t in sorted(set(tb) | set(tn)):
        a, b = tb.get(t, (0, 0)), tn.get(t, (0, 0))
        if a != b:
            print('| %s | %s | %s | %s | %s | %s |' % (q[5:], t, num(a[0]), num(b[0]), num(a[1]), num(b[1])))
unstable = sorted({(b, q[5:]) for b in (B, N, D) for q in S[b] if val(b, q, 'fetches')[1]})
print('\nfetches differ between the rounds of one build:', unstable or 'no')
