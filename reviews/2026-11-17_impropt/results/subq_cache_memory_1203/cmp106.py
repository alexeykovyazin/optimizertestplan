"""cmp106.py <output of the test 106> - compares the queries Mnn (the default SubQueryCacheMemory) with Lnn
(SubQueryCacheMemory = 1M); prints the values and the READS lines: the records of D read by a full scan and
the records of D2 read by the index."""
import io
import re
import sys


def main():
    rows, reads = {}, {}
    cur = None
    for line in io.open(sys.argv[1], encoding='utf-8', errors='replace'):
        line = line.rstrip()
        if line.startswith('Statement failed'):
            print('ERROR after %s: %s' % (cur, line))
        m = re.match(r'^(\w+)\s+(.*)$', line)
        if not m:
            continue
        name, value = m.group(1), m.group(2).strip()
        if name == 'Q':
            cur = value
            if re.match(r'^[ML]R\d\d$', cur):
                reads[cur] = {}
            else:
                rows.setdefault(cur, [])
        elif cur in reads and name in ('DSEQ', 'D2IDX'):
            reads[cur][name] = value
        elif cur in rows and name in ('C', 'S', 'X'):
            rows[cur].append('%s=%s' % (name, value))
    bad = 0
    names = sorted(k for k in rows if k.startswith('M'))
    for q in names:
        low = 'L' + q[1:]
        same = rows.get(low) == rows[q]
        bad += 0 if same else 1
        rm, rl = reads.get('MR' + q[1:], {}), reads.get('LR' + q[1:], {})
        print('%s %-4s %s' % (q[1:], 'ok' if same else 'DIFF', ' '.join(rows[q])))
        if not same:
            print('    L: %s' % ' '.join(rows.get(low, ['<none>'])))
        print('    D full scan / D2 index:  default %s / %s   1M %s / %s' % (
            rm.get('DSEQ'), rm.get('D2IDX'), rl.get('DSEQ'), rl.get('D2IDX')))
    print('queries: %d, different: %d' % (len(names), bad))


if __name__ == '__main__':
    main()
