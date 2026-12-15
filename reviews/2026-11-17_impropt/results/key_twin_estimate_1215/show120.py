"""show120.py <output of the test 120> - prints the tag, the fact (COUNT) and the estimate of every case:
the "rows=" of the top join of the explained plan. A case fails when its estimate is not within 0.5 .. 2
of the fact."""
import io
import re
import sys


def main():
    text = io.open(sys.argv[1], encoding='utf-8', errors='replace').read()
    failed = 0
    seen = 0

    for block in re.split(r'\n(?=Select Expression)', text)[1:]:
        lines = [l for l in block.split('\n') if l.strip()]
        plan = [l.strip() for l in lines if '->' in l]
        result = [l.split() for l in lines if re.match(r'^K\d+ ', l)]

        if not result or not plan:
            continue

        tag, fact = result[0][0], result[0][1]
        joins = [l for l in plan if ' Join ' in l]
        m = re.search(r'^-> (.*?) \(.*\(rows=([\d.]+)\)', joins[0]) if joins else None
        estimate = float(m.group(2)) if m else -1
        ok = bool(m) and 0.5 <= estimate / float(fact) <= 2
        failed += 0 if ok else 1
        seen += 1
        print('%-3s fact %-7s estimate %-10.0f %-18s %s' % (tag, fact, estimate, m.group(1) if m else '?',
                                                             'ok' if ok else 'FAILED'))

    failed += 7 - seen
    print('failed: %d' % failed)
    sys.exit(1 if failed else 0)


if __name__ == '__main__':
    main()
