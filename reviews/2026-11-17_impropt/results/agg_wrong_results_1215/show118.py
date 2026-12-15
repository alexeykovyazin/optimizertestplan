"""show118.py <output of the test 118> - prints the tag, the grouping method of the plan, the semi-join of
the plan and the result of every case. A case fails when its result is wrong. Q1 and Q2 also fail when the
plan is not the one under the test: a sorted aggregation over a semi-join."""
import io
import re
import sys

EXPECTED = {
    'Q1': ['60000', '1530000'],
    'Q2': ['60000', '1530000', '1530000'],
    'Q3': ['60000', '1530000'],
}


def main():
    text = io.open(sys.argv[1], encoding='utf-8', errors='replace').read()
    failed = 0
    seen = set()

    for block in re.split(r'\n(?=Select Expression)', text)[1:]:
        lines = [l for l in block.split('\n') if l.strip()]
        plan = [l.strip() for l in lines if '->' in l]
        result = [l.split() for l in lines if re.match(r'^Q\d+ ', l)]

        if not result or not plan:
            continue

        tag, values = result[0][0], result[0][1:]
        hashed = any(l.startswith('-> Hash Aggregate') for l in plan)
        semi = any('(semi)' in l for l in plan)
        ok = values == EXPECTED[tag]
        note = ''

        if tag != 'Q3' and (hashed or not semi):
            ok = False
            note = ' (not the plan under the test)'

        failed += 0 if ok else 1
        seen.add(tag)
        print('%-3s %-17s %-13s result %-24s %s%s' % (tag, 'Hash Aggregate' if hashed else 'Sort + Aggregate',
                                                    'semi-join' if semi else 'no semi-join', ' '.join(values),
                                                    'ok' if ok else 'FAILED', note))

    failed += len(set(EXPECTED) - seen)
    print('failed: %d' % failed)
    sys.exit(1 if failed else 0)


if __name__ == '__main__':
    main()
