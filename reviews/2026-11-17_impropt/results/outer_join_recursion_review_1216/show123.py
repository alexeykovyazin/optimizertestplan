"""show123.py <output of the test 123> - prints the tag, the COUNT and the number of the outer joins of the plan of
every case. A case fails when its COUNT is not the expected one or its plan has another number of outer joins
(for the cases J: of inner hash joins).
A "Full Outer Join" is counted apart: its own "Hash Join (outer)" is one of the outer joins."""
import io
import re
import sys

# tag: (the expected COUNT, the outer joins of the plan, the full joins of the plan[, the inner hash joins]);
# None - not checked
CASES = {
    'R1': (22, 0, 0), 'R2': (27, 0, 0), 'R3': (5, 0, 0), 'R4': (63, 1, 0), 'R5': (18, 1, 0), 'R6': (27, 1, 1),
    'L1': (4, 1, 0), 'L2': (7, 1, 0), 'L3': (4, 1, 0), 'L4': (4, 1, 0), 'L5': (4, 1, 0), 'L6': (4, 1, 0),
    'L7': (4, 2, 0), 'L8': (7, 1, 1), 'L9': (5, 0, 0),
    'J1': (5, 0, 0, 1), 'J2': (5, 0, 0, 1), 'J3': (4, 0, 0, 0),
    'V1': (7, None, None), 'V2': (7, None, None), 'V3': (7, None, None), 'V4': (6, None, None),
    'V5': (8, None, None), 'V6': (10, None, None), 'V7': (8, None, None),
}


def main():
    text = io.open(sys.argv[1], encoding='utf-8', errors='replace').read()
    failed = 0
    seen = set()
    outer = full = hashInner = 0

    for line in text.split('\n'):
        if line.startswith('Select Expression'):
            outer = full = hashInner = 0
            continue

        if 'Hash Join (inner)' in line:
            hashInner += 1

        if '(outer)' in line:
            outer += 1

        if 'Full Outer Join' in line:
            full += 1

        m = re.match(r'^([A-Z]\d+)\s+(-?\d+)\s*$', line)

        if not m or m.group(1) not in CASES:
            continue

        tag, number = m.group(1), int(m.group(2))
        expected, wantOuter, wantFull = CASES[tag][:3]
        wantHash = CASES[tag][3] if len(CASES[tag]) > 3 else None
        ok = number == expected

        if wantHash is not None:
            ok = ok and hashInner == wantHash

        if wantOuter is not None:
            ok = ok and outer == wantOuter and full == wantFull

        failed += 0 if ok else 1
        seen.add(tag)
        print('%-3s count %-4d expected %-4d outer joins %d (%s) full joins %d (%s) inner hash joins %d (%s) %s' % (
            tag, number, expected, outer, '-' if wantOuter is None else wantOuter,
            full, '-' if wantFull is None else wantFull, hashInner, '-' if wantHash is None else wantHash,
            'ok' if ok else 'FAILED'))

    for tag in sorted(set(CASES) - seen):
        print('%-3s no result                                                FAILED' % tag)

    failed += len(CASES) - len(seen)
    print('failed: %d' % failed)
    sys.exit(1 if failed else 0)


if __name__ == '__main__':
    main()
