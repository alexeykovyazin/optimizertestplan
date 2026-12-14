"""scan4.py <plans.jsonl> [out.json]: left join chains where a one-row lookup (Unique Scan) is joined above a
multiplying, not counted left join (upper bound of the stage 4 scope: the ON conditions are not checked)."""
import json, re, sys
def tree(plan):
    root = {'t': 'root', 'c': [], 'd': -1}; stack = [root]
    for l in plan.split('\n'):
        if not l.strip(): continue
        d = len(l) - len(l.lstrip()); t = l.strip()
        if t.startswith('-> '): t = t[3:]
        n = {'t': t, 'c': [], 'd': d}
        while stack[-1]['d'] >= d: stack.pop()
        stack[-1]['c'].append(n); stack.append(n)
    return root
def text(n): return n['t'] + '\n' + '\n'.join(text(c) for c in n['c'])
def outer(n): return re.match(r'(Nested Loop|Hash) Join \(outer\)', n['t'])
def skip(n):
    while n['t'].startswith('Filter') and len(n['c']) == 1: n = n['c'][0]
    return n
def walk(n, hits):
    if outer(n) and len(n['c']) == 2:
        top_inner = text(n['c'][1]); low = skip(n['c'][0])
        one_row = 'Unique Scan' in top_inner and top_inner.count('Table "') == 1 and 'Range Scan' not in top_inner and 'Count' not in n['c'][1]['t']
        if one_row and outer(low) and len(low['c']) == 2:
            li = text(low['c'][1])
            if 'Unique Scan' not in li and 'counted streams' not in low['t'] and not low['c'][1]['t'].startswith('Count') and li.count('Table "') == 1:
                hits.append(('hash' if low['t'].startswith('Hash') else 'loop') + '>' + ('loop' if n['t'].startswith('Nested') else 'hash'))
    for c in n['c']: walk(c, hits)
res = {}; n = 0
for l in open(sys.argv[1], encoding='utf-8'):
    x = json.loads(l)
    if not x.get('ok') or not x.get('plan'): continue
    n += 1; hits = []; walk(tree(x['plan']), hits)
    if hits: res[x['query']] = hits
kinds = {}
for q, h in res.items():
    for k in set(h): kinds[k] = kinds.get(k, 0) + 1
print('plans', n, 'queries with the pattern', len(res), kinds)
if len(sys.argv) > 2: json.dump(res, open(sys.argv[2], 'w'))
