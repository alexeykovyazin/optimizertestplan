"""show117.py <output of the test 117> - prints the tag, the grouping method of the plan and the result of
every case. A case fails when its result is wrong or its plan has (B3, B4: has not) the sorted aggregation."""
import io
import re
import sys

EXPECTED = {
    'B1': (False, ['4', '2000', '5995']),
    'B2': (False, ['4', '2000', '5995']),
    'B3': (True, ['2000', '2000', '5995']),
    'B4': (True, ['4', '2000', '5995']),
}


def main():
    text = io.open(sys.argv[1], encoding='utf-8', errors='replace').read()
    failed = 0
    seen = set()

    for block in re.split(r'\n(?=Select Expression)', text)[1:]:
        lines = [l for l in block.split('\n') if l.strip()]
        plan = [l.strip() for l in lines if '->' in l]
        result = [l.split() for l in lines if re.match(r'^B\d+ ', l)]

        if not result or not plan:
            continue

        tag, values = result[0][0], result[0][1:]
        hashed = any(l.startswith('-> Hash Aggregate') for l in plan)
        wantHash, sums = EXPECTED[tag]
        ok = hashed == wantHash and values == sums
        failed += 0 if ok else 1
        seen.add(tag)
        print('%-3s %-17s result %-18s %s' % (tag, 'Hash Aggregate' if hashed else 'Sort + Aggregate',
                                              ' '.join(values), 'ok' if ok else 'FAILED'))

    failed += len(set(EXPECTED) - seen)
    print('failed: %d' % failed)
    sys.exit(1 if failed else 0)


if __name__ == '__main__':
    main()
