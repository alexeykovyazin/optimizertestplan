"""The expected results of the test 119 by a model of the data."""
from collections import defaultdict
Srows = [(i, i if i < 900 else None, i % 2) for i in range(1000)]            # id, k, flag
Brows = [(i, i % 1200 if i < 99000 else None, i % 7) for i in range(100000)]  # id, sk, v
byk = defaultdict(list)
for b in Brows: byk[b[1]].append(b)

def lj(srows, on, nullsafe=False):
    """rows of S LEFT JOIN B: (s, b or None)"""
    out = []
    for s in srows:
        cands = byk.get(s[1], []) if (s[1] is not None or nullsafe) else []
        m = [b for b in cands if on(s, b)]
        out += [(s, b) for b in m] if m else [(s, None)]
    return out

def agg(rows):
    return (len(rows), sum(1 for s, b in rows if b), sum((b[2] if b else 0) + s[2] for s, b in rows) if rows else None)

T = lambda s, b: True
print('H1', *agg(lj(Srows, T)))
print('H2', *agg(lj(Srows, lambda s, b: s[2] == 0)))
print('H3', *agg(lj(Srows, lambda s, b: b[2] < s[2] + 3)))
r = [x for x in lj(Srows, T) if x[1] is None]
print('H4', len(r), sum(s[2] for s, b in r))
print('H5', *agg(lj([s for s in Srows if s[0] < 10], T)))
r = sorted(lj(Srows, T), key=lambda x: x[0][0])[:100]
print('H6', len(r), sum(s[0] for s, b in r))
r1 = lj([s for s in Srows if s[0] < 5], T)
r7 = []
for s, b1 in r1:
    m = [b for b in byk.get(s[1], []) if b[0] < 2400] if s[1] is not None else []
    r7 += [(s, b1, b2) for b2 in m] if m else [(s, b1, None)]
print('H7', len(r7), sum((b1[2] if b1 else 0) + (b2[2] if b2 else 0) + s[2] for s, b1, b2 in r7))
print('H8', *agg(lj([], T)))
print('H9', *agg(lj(Srows, lambda s, b: b[0] < 0)))
print('H10', len(lj(Srows, T)))
print('H11', *agg(lj(Srows, T, True)))
tot = 0
for n in (3, 7, 3):
    rows = lj([s for s in Srows if s[0] < n], T)
    tot += sum((b[2] if b else 0) + s[2] + n for s, b in rows)
print('H12', tot)
# H13: SW has 2000 rows (K = ID for ID < 100, NULL for the others), the PAD column is 1000 characters
m13 = [b for b in Brows if b[1] is not None and b[1] < 100]
print('H13', len(m13) + 1900, sum(1000 + b[2] for b in m13) + 1900 * 1000)
