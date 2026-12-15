"""show116.py <output of the test 116> - prints the tag, the grouping method of the plan and the result
of every case. A case fails when its plan does not have the expected method or its result is wrong."""
import io
import re
import sys

EXPECTED = {
    'S1': ('Hash Aggregate', ['100000', '200000', '97501390']),
    'S2': ('Hash Aggregate', ['100', '200000', '97501390']),
    'S3': ('Hash Unique', ['100000', '4999950000']),
    'S4': ('Hash Aggregate', ['200000', '200000', '97501390']),
}
METHODS = ('Hash Aggregate', 'Hash Unique', 'Unique Sort', 'Sort')


def main():
    text = io.open(sys.argv[1], encoding='utf-8', errors='replace').read()
    failed = 0
    seen = set()

    for block in re.split(r'\n(?=Select Expression)', text)[1:]:
        lines = [l for l in block.split('\n') if l.strip()]
        plan = [l.strip() for l in lines if '->' in l]
        result = [l.split() for l in lines if re.match(r'^S\d+ ', l)]

        if not result or not plan:
            continue

        tag, values = result[0][0], result[0][1:]
        method = next((m for m in METHODS if any(l.startswith('-> ' + m) for l in plan)), '?')
        want, sums = EXPECTED[tag]
        ok = any(l.startswith('-> ' + want) for l in plan) and values == sums
        failed += 0 if ok else 1
        seen.add(tag)
        print('%-3s %-15s result %-28s %s' % (tag, method, ' '.join(values), 'ok' if ok else 'FAILED'))

    failed += len(set(EXPECTED) - seen)
    print('failed: %d' % failed)
    sys.exit(1 if failed else 0)


if __name__ == '__main__':
    main()
