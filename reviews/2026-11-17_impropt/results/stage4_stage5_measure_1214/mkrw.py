"""mkrw.py <scan.json> <out dir>: moves a one-row left join (by ALIAS.ID) before the multiplying left join written
before it, when its ON does not read the alias of that join. Writes N.sql (original) and Nu.sql (rewrite)."""
import json, re, sys, io
Q = 'E:/Projects_Big/sqlstorm-fb/queries_fb_all/'
scan = json.load(open(sys.argv[1])); out = sys.argv[2]; done = []
JOIN = re.compile(r'^(\s*)LEFT JOIN (\w+) AS (\w+)\s*$')
def one_row(b):
    on = ' '.join(b['lines'][1:]); a = re.escape(b['alias'])
    return bool(re.search(r'\b%s\.ID\s*=\s*\w+\.\w+|\w+\.\w+\s*=\s*%s\.ID\b' % (a, a), on)) and ' OR ' not in on
def key_join(b):   # joined by its own ID: not multiplying
    return one_row(b)
for q in scan:
    lines = io.open(Q + q, encoding='utf-8').read().replace('\r\n', '\n').split('\n')
    i = 0; items = []          # ('line', text) | ('join', block)
    while i < len(lines):
        m = JOIN.match(lines[i])
        if m:
            ind = len(m.group(1)); j = i + 1
            while j < len(lines) and len(lines[j]) - len(lines[j].lstrip()) > ind: j += 1
            items.append(('join', {'ind': ind, 'alias': m.group(3), 'lines': lines[i:j]})); i = j
        else:
            items.append(('line', lines[i])); i += 1
    changed = False; again = True
    while again:
        again = False
        for k in range(len(items) - 1):
            a, b = items[k], items[k + 1]
            if a[0] == 'join' and b[0] == 'join' and a[1]['ind'] == b[1]['ind'] and one_row(b[1]) and not key_join(a[1]) \
               and not re.search(r'\b%s\.' % re.escape(a[1]['alias']), ' '.join(b[1]['lines'][1:])):
                items[k], items[k + 1] = b, a; changed = again = True
    if changed:
        new = []
        for kind, v in items: new.extend(v['lines'] if kind == 'join' else [v])
        io.open(out + '/' + q, 'w', encoding='utf-8', newline='').write('\n'.join(lines))
        io.open(out + '/' + q[:-4] + 'u.sql', 'w', encoding='utf-8', newline='').write('\n'.join(new))
        done.append(q)
print('pattern', len(scan), 'rewritten', len(done)); print(' '.join(done[:30]))
io.open(out + '/list.txt', 'w', newline='').write('\n'.join(x for q in done for x in (q, q[:-4] + 'u.sql')) + '\n')
