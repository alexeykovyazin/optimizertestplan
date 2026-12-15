"""show121.py <output of the test 121> - prints the tag, the fact (COUNT) and the estimate of every case.
A case fails when its fact is not the expected one or its estimate is outside the allowed range.
The estimate is the "rows=" of the first Filter of the explained plan; for the G cases it is the
"rows=" of the Hash Aggregate (the number of groups)."""
import io
import re
import sys

# tag: (the expected fact, the lowest allowed estimate, the highest allowed estimate, a text the plan must have)
CASES = {
    'R1': (1000, None, None, None),
    'R2': (100, None, None, None),
    'R3': (220, 110, 440, 'Index "EX_T_UP"'),
    'F1': (800, 400, 1600, None),
    'F2': (100, 50, 200, None),
    'F3': (220, 110, 440, None),
    'F4': (800, 400, 1600, None),
    'G1': (3, 2.5, 3.5, None),
    'G2': (3, 2.5, 3.5, None),
    'S1': (143, 72, 286, None),
    'S2': (572, None, None, None),
    'S3': (143, 72, 286, None),
}


def main():
    text = io.open(sys.argv[1], encoding='utf-8', errors='replace').read()
    failed = 0
    seen = set()

    for block in re.split(r'\n(?=Select Expression)', text)[1:]:
        lines = [l for l in block.split('\n') if l.strip()]
        plan = [l.strip() for l in lines if '->' in l]
        result = [l.split() for l in lines if re.match(r'^[RFGS]\d+ ', l)]

        if not result or not plan:
            continue

        tag, fact = result[0][0], int(result[0][1])
        expected, low, high, must = CASES[tag]
        kind = 'Hash Aggregate' if tag.startswith('G') else 'Filter'
        rows = [l for l in plan if l.startswith('-> ' + kind)]
        m = re.search(r'\(rows=([\d.]+)\)', rows[0]) if rows else None
        estimate = float(m.group(1)) if m else -1
        ok = fact == expected

        if low is not None:
            ok = ok and low <= estimate <= high

        if must:
            ok = ok and any(must in l for l in plan)

        failed += 0 if ok else 1
        seen.add(tag)
        print('%-3s fact %-5d expected %-5d estimate %-8.0f %s' % (tag, fact, expected, estimate,
                                                                 'ok' if ok else 'FAILED'))

    failed += len(CASES) - len(seen)
    print('failed: %d' % failed)
    sys.exit(1 if failed else 0)


if __name__ == '__main__':
    main()
