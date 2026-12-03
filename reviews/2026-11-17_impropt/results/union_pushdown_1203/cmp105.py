"""cmp105.py <output of the test 105> - compares the queries Pnn (the default settings) with Nnn
(UnionJoinPushdown = false); prints the plan of Pnn (and of Nnn when it differs) and the READS lines:
the records of A and B read by a full scan / by an index."""
import io
import re
import sys


def main():
    rows, plans, reads = {}, {}, {}
    pending = []
    cur = None
    rec = {}
    for line in io.open(sys.argv[1], encoding='utf-8', errors='replace'):
        line = line.rstrip()
        if line.startswith('PLAN '):
            pending.append(line[5:])
            continue
        if line.startswith('Statement failed'):
            print('ERROR after %s: %s' % (cur, line))
        m = re.match(r'^(\w+)\s+(.*)$', line)
        if not m:
            continue
        name, value = m.group(1), m.group(2).strip()
        if name == 'Q':
            cur = value
            if re.match(r'^[PN]R\d\d$', cur):
                reads[cur] = {}
            else:
                rows.setdefault(cur, [])
                if pending:
                    plans.setdefault(cur, pending)
            pending = []
        elif cur in reads and name in ('ASEQ', 'AIDX', 'BSEQ', 'BIDX'):
            reads[cur][name] = value
        elif cur in rows and name in ('C', 'S', 'X'):
            rows[cur].append('%s=%s' % (name, value))
    bad = 0
    for q in sorted(k for k in rows if k.startswith('P')):
        n = 'N' + q[1:]
        same = rows.get(n) == rows[q]
        bad += 0 if same else 1
        rp, rn = reads.get('PR' + q[1:], {}), reads.get('NR' + q[1:], {})
        fmt = lambda r: '%s+%s / %s+%s' % (r.get('ASEQ'), r.get('BSEQ'), r.get('AIDX'), r.get('BIDX'))
        print('%s %-4s %s' % (q[1:], 'ok' if same else 'DIFF', ' '.join(rows[q])))
        if not same:
            print('    N: %s' % ' '.join(rows.get(n, ['<none>'])))
        print('    reads A+B, full scan / index:  P %s   N %s' % (fmt(rp), fmt(rn)))
        pp, pn = plans.get(q, []), plans.get(n, [])
        print('    P plan: %s' % ' | '.join(pp))
        if pp != pn:
            print('    N plan: %s' % ' | '.join(pn))
    print('queries: %d, different: %d' % (len([k for k in rows if k.startswith('P')]), bad))


if __name__ == '__main__':
    main()
