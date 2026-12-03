"""cmp106.py <output of the test 106> - compares the queries Mnn (the default SubQueryCacheMemory) with Lnn
(SubQueryCacheMemory = 1M) and Snn (SubQueryCacheMemory = 2M); prints the values and the READS lines: the records
of D read by a full scan and the records of D2 read by the index."""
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
            if re.match(r'^[MLS]R\d\d$', cur):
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
        others = [p + q[1:] for p in 'LS' if any(k.startswith(p) for k in rows)]
        same = all(rows.get(o) == rows[q] for o in others)
        bad += 0 if same else 1
        print('%s %-4s %s' % (q[1:], 'ok' if same else 'DIFF', ' '.join(rows[q])))
        for o in others:
            if rows.get(o) != rows[q]:
                print('    %s: %s' % (o[0], ' '.join(rows.get(o, ['<none>']))))
        cells = []
        for p, name in (('M', 'default'), ('L', '1M'), ('S', '2M')):
            r = reads.get(p + 'R' + q[1:])
            if r is not None:
                cells.append('%s %s / %s' % (name, r.get('DSEQ'), r.get('D2IDX')))
        print('    D full scan / D2 index:  ' + '   '.join(cells))
    print('queries: %d, different: %d' % (len(names), bad))


if __name__ == '__main__':
    main()
