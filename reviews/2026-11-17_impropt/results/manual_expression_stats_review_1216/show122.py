"""show122.py <output of the test 122> - prints the tag, the number and the estimate of every case.
A case fails when its number is not the expected one or its estimate is outside the allowed range.
The estimate is the "rows=" of the first Filter of the explained plan above the result line."""
import io
import re
import sys

# tag: (the expected number, the lowest allowed estimate, the highest allowed estimate, a text the plan must have)
CASES = {
    'C1': (1, None, None, None),
    'C2': (1, None, None, None),
    'C3': (1, None, None, None),
    'E1': (143, 72, 286, None),
    'E2': (200, 100, 400, None),
    'L1': (1, None, None, None),
    'T1': (250, 125, 500, None),
    'N1': (1, 0.5, 20, 'Index "S_M"'),
    'N2': (990, 495, 1000, None),
    'D1': (0, None, None, None),
    'D2': (0, None, None, None),
    'M1': (0, None, None, None),
}


def main():
    text = io.open(sys.argv[1], encoding='utf-8', errors='replace').read()
    failed = 0
    seen = set()
    plan = []

    for line in text.split('\n'):
        if line.startswith('Select Expression'):
            plan = []
            continue

        if '->' in line:
            plan.append(line.strip())
            continue

        m = re.match(r'^([A-Z]\d+)\s+(-?\d+)\s*$', line)

        if not m or m.group(1) not in CASES:
            continue

        tag, number = m.group(1), int(m.group(2))
        expected, low, high, must = CASES[tag]
        ok = number == expected
        estimate = None

        if low is not None:
            rows = [l for l in plan if l.startswith('-> Filter')]
            e = re.search(r'\(rows=([\d.]+)\)', rows[0]) if rows else None
            estimate = float(e.group(1)) if e else -1
            ok = ok and low <= estimate <= high

        if must:
            ok = ok and any(must in l for l in plan)

        failed += 0 if ok else 1
        seen.add(tag)
        plan = []
        print('%-3s number %-5d expected %-5d estimate %-8s %s' % (
            tag, number, expected, '-' if estimate is None else '%.0f' % estimate,
            'ok' if ok else 'FAILED'))

    for tag in sorted(set(CASES) - seen):
        print('%-3s no result                                FAILED' % tag)

    failed += len(CASES) - len(seen)
    print('failed: %d' % failed)
    sys.exit(1 if failed else 0)


if __name__ == '__main__':
    main()
