"""cmp103.py <output of the test 103> - compares the queries Jnn (SubQueryConversion = true) with Snn (the default
settings) and prints the number of PLAN lines of every query: one line means a join, more mean a sub-query."""
import io
import re
import sys


def main():
    rows = {}       # 'J01' -> [values]
    plans = {}      # 'J01' -> [PLAN lines]
    pending = []
    cur = None
    for line in io.open(sys.argv[1], encoding='utf-8', errors='replace'):
        line = line.rstrip()
        if line.startswith('PLAN '):
            pending.append(line)
            continue
        m = re.match(r'^(\w+)\s+(.*)$', line)
        if not m:
            continue
        name, value = m.group(1), m.group(2).strip()
        if name == 'Q':
            cur = value
            rows.setdefault(cur, [])
            if pending:
                plans.setdefault(cur, pending)
                pending = []
        elif cur and name in ('C', 'S', 'X'):
            rows[cur].append('%s=%s' % (name, value))
    bad = 0
    for q in sorted(k for k in rows if k.startswith('J')):
        s = 'S' + q[1:]
        same = rows.get(s) == rows[q]
        bad += 0 if same else 1
        jp, sp = plans.get(q, []), plans.get(s, [])
        print('%s %-4s plan lines J/S: %d/%d  %s' % (q[1:], 'ok' if same else 'DIFF', len(jp), len(sp),
                                                    ' '.join(rows[q])))
        if not same:
            print('    S: %s' % ' '.join(rows.get(s, ['<none>'])))
        for p in jp:
            print('    J %s' % p)
    print('queries: %d, different: %d' % (len([k for k in rows if k.startswith('J')]), bad))


if __name__ == '__main__':
    main()
