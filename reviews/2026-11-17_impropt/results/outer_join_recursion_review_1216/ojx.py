"""ojx.py <work dir> <cmd> ... - a random differential test of OuterJoinConversion.

setup <name=root> ...        create the database and its copies, write the aliases
run <seed> <count> [alias,..] generate the queries, run them through the aliases
cmp <base alias> [alias,..]   compare the result rows
show <alias> <tag>            the query, the rows and the plan

Every query prints one row of order-independent sums. The alias with OuterJoinConversion = false is the base:
no outer join is converted there, so its rows are the reference."""
import collections
import io
import os
import random
import re
import shutil
import subprocess
import sys

WORK = sys.argv[1]
CMD = sys.argv[2]
ALL = ['SubQueryConversion = true', 'TableExpressionJoinByCost = true', 'SpecialJoinOrderByCost = true']
OFF = ['OuterJoinConversion = false']
CONFIGS = collections.OrderedDict([
    ('off_plain', OFF),
    ('on_plain', []),
    ('off_all', OFF + ALL),
    ('on_all', ALL),
])
ROOTFILE = os.path.join(WORK, 'roots.txt')


def roots():
    return collections.OrderedDict(l.strip().split('=', 1) for l in open(ROOTFILE) if l.strip())


def aliases():
    return ['%s_%s' % (r, c) for r in roots() for c in CONFIGS]


def dbfile(alias):
    return os.path.join(WORK, alias + '.fdb').replace('\\', '/')


def table_rows(n, seed):
    rnd = random.Random(seed)
    rows = []
    for i in range(1, n + 1):
        a = rnd.choice([None, None, 1, 2, 3, 4, 5])
        b = rnd.choice([None, 1, 1, 2, 3])
        f = rnd.choice([None, None] + list(range(1, 13)))
        rows.append((i, a, b, f))
    return rows


def setup_sql():
    out = ['set bail on;', "create database '%s' user 'SYSDBA';" % dbfile('seed')]
    for t, n in (('t1', 12), ('t2', 10), ('t3', 9), ('t4', 8), ('t5', 7)):
        out.append('create table %s (id int not null primary key, a int, b int, f int);' % t)
        for r in table_rows(n, t):
            out.append('insert into %s values (%s);' % (t, ', '.join('null' if v is None else str(v) for v in r)))
    out.append('commit;')
    out += [
        'create index t1_f on t1 (f);', 'create index t2_f on t2 (f);', 'create index t3_a on t3 (a);',
        'create index t4_f on t4 (f);', 'create index t5_a on t5 (a);',
        'create view v3 as select id, a, b, f from t3 where b is not null;',
        'create view vc as select id, coalesce(a, 0) as a, b, f from t4;',
        'create view v12 as select x.id, x.a, y.b, y.f from t1 x left join t2 y on y.f = x.id;',
        'create view v45 as select x.id, x.a, y.b, y.f from t4 x left join t5 y on y.a = x.a where y.b > 0;',
        'commit;',
    ]
    return '\n'.join(out) + '\n'


def isql(root, args, script):
    p = subprocess.run([os.path.join(root, 'isql.exe'), '-q'] + args, input=script.encode('ascii'), cwd=WORK,
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    return p.stdout.decode('latin-1')


def setup(pairs):
    os.makedirs(WORK, exist_ok=True)
    open(ROOTFILE, 'w').write('\n'.join(pairs) + '\n')
    rs = roots()
    for f in os.listdir(WORK):
        if f.lower().endswith(".fdb"):
            os.remove(os.path.join(WORK, f))
    first = list(rs.values())[0]
    res = isql(first, [], setup_sql())
    print('setup errors:', res.count('Statement failed'), res[-300:] if 'Statement failed' in res else '')
    for name, root in rs.items():
        conf = os.path.join(root, 'databases.conf')
        text = open(conf, encoding='ascii', errors='replace').read()
        marker = '# --- ojx aliases ---'
        if marker in text:
            text = text[:text.index(marker)]
        lines = [marker]
        for c, params in CONFIGS.items():
            alias = '%s_%s' % (name, c)
            lines.append('%s = %s' % (alias, dbfile(alias)))
            if params:
                lines += ['{'] + ['\t' + p for p in params] + ['}']
            shutil.copyfile(dbfile('seed'), dbfile(alias))
        open(conf, 'w', encoding='ascii', newline='\r\n').write(text.rstrip() + '\n\n' + '\n'.join(lines) + '\n')


# ---------------------------------------------------------------- the generator

class Gen:
    def __init__(self, rnd):
        self.r = rnd
        self.n = 0

    def alias(self, p):
        self.n += 1
        return '%s%d' % (p, self.n)

    def leaf(self):
        r = self.r.random()
        if r < 0.72:
            t = self.r.choice(['t1', 't2', 't3', 't4', 't5'])
        elif r < 0.80:
            t = 'v3'
        elif r < 0.86:
            t = 'vc'
        elif r < 0.94:
            t = 'v12'
        else:
            t = 'v45'
        a = self.alias('x')
        return '%s %s' % (t, a), ['%s.%s' % (a, c) for c in ('id', 'a', 'b', 'f')]

    def cond(self, lcols, rcols, on):
        l, r = self.r.choice(lcols), self.r.choice(rcols)
        l2, r2 = self.r.choice(lcols), self.r.choice(rcols)
        k = self.r.random()
        if k < 0.50:
            return '%s = %s' % (l, r)
        if k < 0.58:
            return '%s = %s and %s > 1' % (l, r, r2)
        if k < 0.64:
            return 'coalesce(%s, 0) = coalesce(%s, 0)' % (l, r)
        if k < 0.70:
            return '%s is not distinct from %s' % (l, r)
        if k < 0.76:
            return '(%s = %s or %s is null)' % (l, r, r)
        if k < 0.81:
            return '%s = %s + 0' % (l, r)
        if k < 0.85:
            return '%s in (%s, 3)' % (l, r)
        if k < 0.89:
            return '%s = %s and %s is null' % (l, r, l2)
        if k < 0.93:
            return '%s between %s and %s + 2' % (l, r, r)
        if k < 0.96:
            return '%s = %s and %s is not null' % (l, r, r2)
        return '%s <= %s' % (l, r) if on else '%s <> %s' % (l, r)

    def filt(self, cols):
        c = self.r.choice(cols)
        k = self.r.random()
        if k < 0.30:
            return '%s = %d' % (c, self.r.randint(1, 4))
        if k < 0.45:
            return '%s > %d' % (c, self.r.randint(0, 3))
        if k < 0.53:
            return '%s is null' % c
        if k < 0.60:
            return '%s is not null' % c
        if k < 0.67:
            return 'coalesce(%s, 0) = 0' % c
        if k < 0.74:
            return '%s = %s' % (c, self.r.choice(cols))
        if k < 0.80:
            return 'exists (select 1 from t5 z where z.a = %s)' % c
        if k < 0.86:
            return '%s in (select z.b from t4 z)' % c
        if k < 0.91:
            return 'not exists (select 1 from t5 z where z.a = %s)' % c
        if k < 0.95:
            return '%s not in (select z.id from t5 z where z.id > 4)' % c
        return '(%s = 1 or %s = 2)' % (c, self.r.choice(cols))

    def source(self, depth):
        """Returns the text of a FROM item and the list of the columns it exposes."""
        k = self.r.random()
        if depth <= 0 or k < 0.30:
            return self.leaf()
        if k < 0.80:
            ls, lc = self.source(depth - 1)
            rs, rc = self.source(depth - 1)
            jt = self.r.choices(['left join', 'join', 'right join', 'full join'], [46, 36, 9, 9])[0]
            sql = '%s %s %s on %s' % (ls, jt, rs, self.cond(lc, rc, True))
            if self.r.random() < 0.5:
                sql = '(%s)' % sql
            return sql, lc + rc
        # a derived table
        s, cols = self.source(depth - 1)
        d = self.alias('d')
        n = self.r.randint(1, min(4, len(cols)))
        picked = self.r.sample(cols, n)
        items, outs = [], []
        for i, c in enumerate(picked):
            e = self.r.random()
            expr = c if e < 0.80 else ('coalesce(%s, 0)' % c if e < 0.88 else ('%s + 1' % c if e < 0.95 else '1'))
            items.append('%s as c%d' % (expr, i + 1))
            outs.append('%s.c%d' % (d, i + 1))
        where = ' where %s' % self.filt(cols) if self.r.random() < 0.25 else ''
        m = self.r.random()
        order = ' order by %s' % ', '.join(str(i + 1) for i in range(n))
        if m < 0.45:
            sql = 'select %s from %s%s' % (', '.join(items), s, where)
        elif m < 0.55:
            sql = 'select distinct %s from %s%s' % (', '.join(items), s, where)
        elif m < 0.63:
            sql = 'select %s from %s%s%s' % (', '.join(items), s, where, order)
        elif m < 0.80:
            sql = 'select first %d %s from %s%s%s' % (self.r.randint(1, 9), ', '.join(items), s, where, order)
        elif m < 0.90:
            sql = 'select first %d skip %d %s from %s%s%s' % (self.r.randint(1, 9), self.r.randint(1, 5),
                                                             ', '.join(items), s, where, order)
        elif m < 0.94:
            sql = 'select %s, row_number() over (order by %s) as c%d from %s%s' % (
                ', '.join(items), ', '.join(picked), n + 1, s, where)
            outs.append('%s.c%d' % (d, n + 1))
        else:
            sql = 'select %s, count(*) as c%d from %s%s group by %s' % (
                ', '.join(items), n + 1, s, where, ', '.join(str(i + 1) for i in range(n)))
            outs.append('%s.c%d' % (d, n + 1))
        return '(%s) %s' % (sql, d), outs

    def query(self):
        self.n = 0
        s, cols = self.source(self.r.choice([2, 2, 3, 3, 4]))
        nf = self.r.choices([0, 1, 2], [40, 45, 15])[0]
        where = ' where ' + ' and '.join(self.filt(cols) for _ in range(nf)) if nf else ''
        sums = ['count(*)']
        for i, c in enumerate(cols[:14]):
            sums.append('sum(coalesce(%s, -7) * %d)' % (c, 2 * i + 3))
        return 'select %s from %s%s' % (', '.join(sums), s, where)


def queries(seed, count):
    g = Gen(random.Random(seed))
    return [('q%d_%d' % (seed, i), g.query()) for i in range(count)]


def run(seed, count, only):
    qs = queries(seed, count)
    io.open(os.path.join(WORK, 'queries.txt'), 'w', encoding='ascii', newline='\n').write(
        '\n'.join('%s\t%s' % q for q in qs) + '\n')
    for name, root in roots().items():
        for c in CONFIGS:
            a = '%s_%s' % (name, c)
            if only and a not in only:
                continue
            rest, out, crashes = list(qs), '', []
            while rest:
                script = ['set heading off;', 'set explain on;']
                for tag, sql in rest:
                    script.append("select '@@@ %s' from rdb$database;" % tag)
                    script.append(sql + ';')
                script.append("select '@@@ END' from rdb$database;")
                part = isql(root, ['-user', 'SYSDBA', a], '\n'.join(script) + '\n')
                if '@@@ END' in part:
                    out += part
                    break
                # the process stopped: the last tag printed is the query that stopped it
                tags = re.findall(r'(?m)^@@@ (\S+)\s*$', part)
                if not tags:
                    out += part + '\nNO OUTPUT\n'
                    break
                last = tags[-1]
                crashes.append(last)
                out += part[:part.rindex('@@@ ' + last)] + '@@@ %s\nCRASH\n' % last
                rest = rest[[t for t, _ in rest].index(last) + 1:]
            io.open(os.path.join(WORK, a + '.out'), 'w', encoding='latin-1', newline='\n').write(out)
            print(a, len(qs), 'queries,', out.count('Statement failed'), 'failed,', len(crashes), 'crashes', crashes[:8], flush=True)


PLANLINE = re.compile(r'^\s*(->|Select Expression|Sub-query|Cursor |PLAN )')


def load(alias):
    text = io.open(os.path.join(WORK, alias + '.out'), encoding='latin-1').read()
    res = collections.OrderedDict()
    parts = re.split(r'(?m)^@@@ (\S+)\s*$', text)
    for i in range(1, len(parts) - 1, 2):
        tag, body = parts[i], parts[i + 1]
        lines = [l.rstrip() for l in body.splitlines() if l.strip()]
        plan = [l for l in lines if PLANLINE.match(l)]
        data = [' '.join(l.split()) for l in lines if not PLANLINE.match(l)]
        while plan and ('RDB$DATABASE' in plan[-1] or plan[-1].strip() == 'Select Expression'):
            plan.pop()
        res[tag] = (data, plan)
    return res


def cmp(base, others):
    b = load(base)
    for o in others:
        x = load(o)
        diff = [t for t in b if t in x and b[t][0] != x[t][0]]
        outer = lambda r: sum(1 for l in r[1] if '(outer)' in l or 'Full Outer Join' in l)
        fewer = sum(1 for t in b if t in x and outer(x[t]) < outer(b[t]))
        print('%s vs %s: queries %d (%d common), fewer outer joins %d, RESULT DIFFERS %d' % (
            base, o, len(b), len([t for t in b if t in x]), fewer, len(diff)))
        for t in diff[:40]:
            print('   ', t, '|', ' / '.join(b[t][0])[:70], '|', ' / '.join(x[t][0])[:70])


def show(alias, tag):
    qs = dict(l.rstrip('\n').split('\t', 1) for l in open(os.path.join(WORK, 'queries.txt')))
    r = load(alias)[tag]
    print('==', alias, tag)
    print(qs.get(tag))
    print(r[0])
    print('\n'.join(r[1]))


if CMD == 'setup':
    setup(sys.argv[3:])
elif CMD == 'run':
    run(int(sys.argv[3]), int(sys.argv[4]), sys.argv[5].split(',') if len(sys.argv) > 5 else None)
elif CMD == 'cmp':
    cmp(sys.argv[3], sys.argv[4].split(',') if len(sys.argv) > 4 else [a for a in aliases() if a != sys.argv[3]])
elif CMD == 'show':
    for a in sys.argv[3].split(','):
        show(a, sys.argv[4])
