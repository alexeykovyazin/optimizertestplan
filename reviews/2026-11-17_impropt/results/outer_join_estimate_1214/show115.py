"""show115.py <output of the test 115> - prints the tag, the fact (COUNT) and the estimate of every case:
the "rows=" of the top join of the explained plan. A checked case fails when its estimate is not within
0.5 .. 2 of the fact; the case A1 fails without "Hash Aggregate" in its plan or with wrong sums; the case
F1 fails when its top join is not a nested loop by the index V_PID or with wrong sums."""
import io
import re
import sys

CHECKED = ('E1', 'E2', 'E3', 'E4', 'E6', 'E7')


def main():
    text = io.open(sys.argv[1], encoding='utf-8', errors='replace').read()
    failed = 0

    for block in re.split(r'\n(?=Select Expression)', text)[1:]:
        lines = [l for l in block.split('\n') if l.strip()]
        plan = [l.strip() for l in lines if '->' in l]
        result = [l.split() for l in lines if re.match(r'^[EAF]\d+ ', l)]

        if not result or not plan:
            continue

        tag, fact = result[0][0], result[0][1]
        joins = [l for l in plan if ' Join ' in l]
        m = re.search(r'^-> (.*?) \(.*?\(rows=([\d.]+)\)', joins[0]) if joins else None
        estimate = float(m.group(2)) if m else -1
        verdict = ''

        if tag in CHECKED:
            ok = m and 0.5 <= estimate / float(fact) <= 2
            verdict = 'ok' if ok else 'FAILED'
            failed += 0 if ok else 1
        elif tag == 'A1':
            ok = any('Hash Aggregate' in l for l in plan) and result[0][1:] == ['20000', '300000', '300000']
            verdict = 'ok (hash aggregation, sums)' if ok else 'FAILED'
            failed += 0 if ok else 1
        elif tag == 'F1':
            ok = bool(m) and m.group(1) == 'Nested Loop Join' and any('Index "V_PID"' in l for l in plan) and \
                result[0][1:] == ['5000', '75000', '75000']
            verdict = 'ok (nested loop by the index, sums)' if ok else 'FAILED'
            failed += 0 if ok else 1

        print('%-3s fact %-7s estimate %-10.0f %-26s %s' % (tag, fact, estimate, m.group(1) if m else '?', verdict))

    print('failed: %d' % failed)
    sys.exit(1 if failed else 0)


if __name__ == '__main__':
    main()
