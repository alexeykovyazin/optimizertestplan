"""show119.py <output of the test 119> - prints the tag, the method of the hash left join of the plan and
the result of every case. A case fails when its result is wrong, or when the method of its plan is not the
expected one: "hashed" - the plan must show "outer side hashed", "usual" - it must not, "any" - not checked."""
import io
import re
import sys

EXPECTED = {
    'H1': ('hashed', ['74500', '74400', '260449']),
    'H2': ('hashed', ['37750', '37200', '112095']),
    'H3': ('hashed', ['37301', '37201', '69139']),
    'H4': ('hashed', ['100', '50']),
    'H5': ('hashed', ['830', '830', '2899']),
    'H6': ('any', ['100', '17']),
    'H7': ('hashed', ['830', '5144']),
    'H8': ('hashed', ['0', '0', '<null>']),
    'H9': ('hashed', ['1000', '0', '500']),
    'H10': ('usual', ['74500']),
    'H11': ('hashed', ['174400', '174400', '610199']),
    'H12': ('hashed', ['9201']),
    'H13': ('usual', ['10200', '10224897']),
}


def main():
    text = io.open(sys.argv[1], encoding='utf-8', errors='replace').read()
    failed = 0
    seen = set()

    plan = []

    # the plan of a case: every plan line since the row of the case before (the plan of a
    # subquery is printed before "Select Expression")
    for line in text.split('\n'):
        if '->' in line:
            plan.append(line.strip())
            continue

        if not re.match(r'^H\d+ ', line):
            continue

        tag, values = line.split()[0], line.split()[1:]
        hashed = any('outer side hashed' in l for l in plan)
        plan = []
        want, numbers = EXPECTED[tag]
        ok = values == numbers
        note = ''

        if ok and want != 'any' and hashed != (want == 'hashed'):
            ok = False
            note = ' (the method is not the expected one: %s)' % want

        failed += 0 if ok else 1
        seen.add(tag)
        print('%-4s %-18s result %-24s %s%s' % (tag, 'outer side hashed' if hashed else 'usual',
                                                ' '.join(values), 'ok' if ok else 'FAILED', note))

    failed += len(set(EXPECTED) - seen)
    print('failed: %d' % failed)
    sys.exit(1 if failed else 0)


if __name__ == '__main__':
    main()
