"""show107.py <output of the test 107> - prints the tag, the fact (COUNT) and the estimate of every query: the
"rows=" of the first plan line under the aggregate; for B9 the "rows=" of the table TN."""
import io
import re
import sys


def main():
    text = io.open(sys.argv[1], encoding='utf-8', errors='replace').read()

    for block in re.split(r'\n(?=Select Expression)', text)[1:]:
        lines = [l for l in block.split('\n') if l.strip()]
        plan = [l.strip() for l in lines if '->' in l]
        result = [l.split() for l in lines if re.match(r'^[ABC]\d+ ', l)]

        if not result or not plan:
            continue

        tag, fact = result[0][0], result[0][-1]
        top = plan[1] if 'Aggregate' in plan[0] and len(plan) > 1 else plan[0]

        if tag == 'B9':
            top = [l for l in plan if 'Table "TN"' in l][0]

        m = re.search(r'^-> (.*?)( \(keys.*?\))? \(rows=([\d.]+)\)', top)
        print('%-4s fact %-7s estimate %-10s %s' % (tag, fact, m.group(3) if m else '?', m.group(1) if m else top))


if __name__ == '__main__':
    main()
