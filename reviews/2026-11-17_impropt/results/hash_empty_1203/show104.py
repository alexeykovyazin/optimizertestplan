"""show104.py <output of the test 104> - one line per query: the plan, the result, the READS line."""
import io, re, sys
cur = {}
plan = []
for line in io.open(sys.argv[1], encoding='utf-8', errors='replace'):
    line = line.rstrip()
    if line.startswith('PLAN '):
        plan.append(line[5:])
        continue
    if line.startswith('Statement failed') or 'SQLSTATE' in line:
        print('ERROR', line)
    m = re.match(r'^(\w+)\s+(.*)$', line)
    if not m:
        if cur:
            if cur.get('Q', '').startswith('R'):
                print('   %s reads F/D1/D2/G: %s / %s / %s / %s' % (cur['Q'], cur.get('F'), cur.get('D1'), cur.get('D2'), cur.get('G')))
            elif 'Q' in cur:
                print('%s %s  %s' % (cur['Q'], ' '.join('%s=%s' % (k, v) for k, v in cur.items() if k != 'Q'), ' | '.join(plan)))
                plan = []
            cur = {}
        continue
    cur[m.group(1)] = m.group(2).strip()
