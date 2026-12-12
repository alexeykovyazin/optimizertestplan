"""rvx.py <engine root> <work dir> [gen|run|cmp ...] - a differential battery for the notes 4.102-4.104.

The same database is read through several aliases with different optimizer switches. Every query prints one row of
order-independent sums, so the rows of the aliases must be equal; the plans may differ."""
import collections
import io
import os
import re
import shutil
import subprocess
import sys

ROOT, WORK = sys.argv[1], sys.argv[2]
CONV = ['SubQueryConversion = true']
ALIASES = collections.OrderedDict([
    ('rx_plain', []),
    ('rx_conv', CONV),
    ('rx_te', CONV + ['TableExpressionJoinByCost = true']),
    ('rx_sj', CONV + ['SpecialJoinOrderByCost = true']),
    ('rx_all', CONV + ['TableExpressionJoinByCost = true', 'SpecialJoinOrderByCost = true']),
    ('rx_teonly', ['TableExpressionJoinByCost = true']),
])
def dbfile(alias):
    return os.path.join(WORK, alias + '.fdb').replace('\\', '/')


DB = dbfile('rx_plain')

SETUP = """
set bail on;
create database '%s' user SYSDBA default character set utf8;
create table t1 (id int not null, a int, b int, n int);
create table t2 (id int not null, t1_id int, v int, k int);
create table t3 (id int not null, t2_id int, w int);
create table d (id int not null, nm varchar(10));
commit;
set term ^;
execute block as declare i int = 1; begin
  while (i <= 2000) do begin
    insert into t1 values (:i, mod(:i, 50), mod(:i, 7), iif(mod(:i, 10) = 0, null, mod(:i, 300)));
    i = i + 1;
  end
  i = 1;
  while (i <= 6000) do begin
    insert into t2 values (:i,
      case when mod(:i, 97) = 0 then null when :i <= 5000 then mod(:i * 7, 1500) + 1 else 2200 + mod(:i, 100) end,
      mod(:i, 13), iif(mod(:i, 11) = 0, null, mod(:i, 40)));
    i = i + 1;
  end
  i = 1;
  while (i <= 4000) do begin
    insert into t3 values (:i, mod(:i * 3, 7000) + 1, mod(:i, 50));
    i = i + 1;
  end
  i = 0;
  while (i < 50) do begin insert into d values (:i, 'n' || :i); i = i + 1; end
end^
set term ;^
commit;
alter table t1 add constraint t1_pk primary key (id);
alter table t2 add constraint t2_pk primary key (id);
alter table t3 add constraint t3_pk primary key (id);
alter table d add constraint d_pk primary key (id);
create index t2_t1 on t2 (t1_id);
create index t2_k on t2 (k);
create index t3_t2 on t3 (t2_id);
create index t1_a on t1 (a);
create index t1_n on t1 (n);
commit;
create view v_agg (kx, px) as select t1_id, count(*) from t2 group by t1_id;
create view v_un (kx, px) as select t1_id, v from t2 union all select t2_id, w from t3;
commit;
""" % DB

EXPR = collections.OrderedDict([
    ('AGG', '(select t1_id kx, count(*) px from t2 group by t1_id)'),
    ('AGH', '(select t1_id kx, sum(v) px from t2 group by t1_id having count(*) > 2)'),
    ('DIS', '(select distinct t1_id kx, 1 px from t2)'),
    ('UNA', '(select t1_id kx, v px from t2 union all select t2_id, w from t3)'),
    ('UND', '(select t1_id kx, 0 px from t2 union select t2_id, 0 from t3)'),
    ('ROW', '(select first 300 t1_id kx, v px from t2 order by id)'),
    ('SKP', '(select t1_id kx, v px from t2 order by id rows 101 to 400)'),
    ('WNP', '(select t1_id kx, row_number() over (partition by t1_id order by id) px from t2)'),
    ('WNG', '(select t1_id kx, row_number() over (order by id) px from t2)'),
    ('AGJ', '(select t2.t1_id kx, count(*) px from t2 join t3 on t3.t2_id = t2.id group by t2.t1_id)'),
    ('AG0', '(select max(t1_id) - 2000 kx, count(*) px from t2)'),
    ('NKY', '(select k kx, count(*) px from t2 group by k)'),
    ('VAG', 'v_agg'),
    ('VUN', 'v_un'),
])
FILT = collections.OrderedDict([('3', 't1.id between 10 and 12'), ('M', 't1.a = 7'), ('A', '1 = 1')])

TEMPL = collections.OrderedDict([
    # the special joins over a table expression (4.102)
    ('EX', 'select count(*), sum(t1.id) from t1 where {F} and exists (select 1 from {X} g where g.kx = t1.id)'),
    ('EXP', 'select count(*), sum(t1.id) from t1 where {F} and exists (select 1 from {X} g where g.kx = t1.id and g.px > 1)'),
    ('EXB', 'select count(*), sum(t1.id) from t1 where {F} and exists (select 1 from {X} g where g.kx = t1.id and g.px = t1.b)'),
    ('EXN', 'select count(*), sum(t1.id) from t1 where {F} and exists (select 1 from {X} g where g.kx is not distinct from t1.n)'),
    ('EXL', 'select count(*), sum(t1.id) from t1 where {F} and exists (select 1 from {X} g where g.kx < t1.b)'),
    ('NX', 'select count(*), sum(t1.id) from t1 where {F} and not exists (select 1 from {X} g where g.kx = t1.id)'),
    ('NXP', 'select count(*), sum(t1.id) from t1 where {F} and not exists (select 1 from {X} g where g.kx = t1.id and g.px > 1)'),
    ('IN', 'select count(*), sum(t1.id) from t1 where {F} and t1.n in (select g.kx from {X} g)'),
    ('NI', 'select count(*), sum(t1.id) from t1 where {F} and t1.n not in (select g.kx from {X} g)'),
    ('NIN', 'select count(*), sum(t1.id) from t1 where {F} and t1.n not in (select g.kx from {X} g where g.kx is not null)'),
    # the joins with a table expression in FROM (4.103)
    ('IJ', 'select count(*), sum(t1.id), sum(g.px) from t1 join {X} g on g.kx = t1.id where {F}'),
    ('IJN', 'select count(*), sum(t1.id), sum(g.px) from t1 join {X} g on g.kx = t1.n where {F}'),
    ('IJE', 'select count(*), sum(t1.id), sum(g.px) from t1 join {X} g on g.kx + 0 = t1.id where {F}'),
    ('IJ2', 'select count(*), sum(t1.id), sum(g.px) from t1 join {X} g on g.kx = t1.id and g.px = t1.b where {F}'),
    ('IJ3', 'select count(*), sum(t1.id), sum(g.px), sum(x.id) from t1 join t2 x on x.t1_id = t1.id join {X} g on g.kx = t1.id where {F}'),
    ('LJ', 'select count(*), sum(t1.id), sum(g.px), count(g.kx) from t1 left join {X} g on g.kx = t1.id where {F}'),
    ('LJP', 'select count(*), sum(t1.id), sum(g.px), count(g.kx) from t1 left join {X} g on g.kx = t1.id and g.px > 1 where {F}'),
    ('LJB', 'select count(*), sum(t1.id), sum(g.px), count(g.kx) from t1 left join {X} g on g.kx = t1.id and t1.b = 3 where {F}'),
    ('LJW', 'select count(*), sum(t1.id), sum(g.px), count(g.kx) from t1 left join {X} g on g.kx = t1.id where {F} and g.kx is null'),
    ('LJN', 'select count(*), sum(t1.id), sum(g.px), count(g.kx) from t1 left join {X} g on g.kx is not distinct from t1.n where {F}'),
    ('LJ3', 'select count(*), sum(t1.id), sum(g.px), sum(x.id) from t1 join t2 x on x.t1_id = t1.id left join {X} g on g.kx = t1.id where {F}'),
    ('RJ', 'select count(*), sum(t1.id), sum(g.px), count(g.kx) from {X} g left join t1 on t1.id = g.kx and {F} where g.px < 3'),
    ('CTE', 'with g as (select * from {X}) select count(*), sum(t1.id), sum(g.px), count(g.kx) from t1 left join g on g.kx = t1.id where {F}'),
    # the place of the semi-join in the join order (4.104), with a table expression as the sub-query
    ('SJX', 'select count(*), sum(t1.id), sum(x.id) from t1 join t2 x on x.t1_id = t1.id where {F} and exists (select 1 from {X} g where g.kx = t1.id)'),
    ('SJY', 'select count(*), sum(t1.id), sum(x.id) from t1, t2 x where x.t1_id = t1.id and {F} and exists (select 1 from {X} g where g.kx = x.v and g.px = t1.b)'),
])

# the place of the semi-join in the join order (4.104), plain tables
PLACE = collections.OrderedDict([
    ('S01', 'select count(*), sum(t2.id) from t1 join t2 on t2.t1_id = t1.id where {F} and exists (select 1 from t3 where t3.t2_id = t2.id)'),
    ('S02', 'select count(*), sum(t2.id) from t1, t2 where t2.t1_id = t1.id and {F} and exists (select 1 from t3 where t3.t2_id = t2.id)'),
    ('S03', 'select count(*), sum(t2.id) from t1 join t2 on t2.t1_id = t1.id where {F} and exists (select 1 from t3 where t3.w = t1.a)'),
    ('S04', 'select count(*), sum(t2.id) from t1 join t2 on t2.t1_id = t1.id where {F} and exists (select 1 from t3 where t3.t2_id = t2.id and t3.w = t1.a)'),
    ('S05', 'select count(*), sum(t2.id), sum(d.id) from t1 join t2 on t2.t1_id = t1.id join d on d.id = t1.a where {F} and exists (select 1 from t3 where t3.w = d.id and t3.t2_id < 50)'),
    ('S06', 'select count(*), sum(t2.id), min(t2.v), max(t1.b), list(distinct t1.b) from t1 join t2 on t2.t1_id = t1.id where {F} and exists (select 1 from t3 where t3.w = t1.a and t3.id < 20)'),
    ('S07', 'select count(*), sum(c), sum(s) from (select t1.b, count(*) c, sum(t2.id) s from t1 join t2 on t2.t1_id = t1.id where {F} and exists (select 1 from t3 where t3.w = t1.a and t3.id < 20) group by t1.b)'),
    ('S08', 'select count(*), sum(t2.id) from t1 join t2 on t2.t1_id = t1.id where {F} and exists (select 1 from t3 where t3.w = t1.a and t3.id < 20) and exists (select 1 from d where d.id = t2.v)'),
    ('S09', 'select count(*), sum(t2.id) from t1 join t2 on t2.t1_id = t1.id where {F} and t1.a in (select t3.w from t3 where t3.id < 20)'),
    ('S10', 'select count(*), sum(t2.id) from t1 join t2 on t2.t1_id = t1.id where {F} and not exists (select 1 from t3 where t3.w = t1.a and t3.id < 20)'),
    ('S11', 'select count(*), sum(t2.id) from t1 join t2 on t2.t1_id = t1.id left join d on d.id = t2.k where {F} and exists (select 1 from t3 where t3.w = t1.a and t3.id < 20)'),
    ('S12', 'select count(*), sum(t2.id) from t1 join t2 on t2.t1_id = t1.id + 0 where {F} and exists (select 1 from t3 where t3.w = t1.a and t3.id < 20)'),
    ('S13', 'select count(*), sum(q.id) from (select first 100000 t2.id, t1.a from t1 join t2 on t2.t1_id = t1.id where {F} and exists (select 1 from t3 where t3.w = t1.a and t3.id < 20)) q'),
    ('S14', 'select count(*), sum(t2.id), sum(t3.id) from t1 join t2 on t2.t1_id = t1.id join t3 on t3.t2_id = t2.id where {F} and exists (select 1 from d where d.id = t1.b + 40)'),
    ('S15', 'select count(*), sum(t2.id) from t1 join t2 on t2.t1_id = t1.id where {F} and exists (select 1 from t3 where t3.w = t1.a and t3.id < 20) and t2.v > t1.b'),
    ('S16', 'select count(*), sum(t2.id) from t1 join t2 on t2.t1_id = t1.id where {F} and (t1.b = 1 or exists (select 1 from t3 where t3.w = t1.a and t3.id < 20))'),
    ('S17', 'select count(*), sum(i), sum(a) from (select distinct t2.id i, t1.a a from t1 join t2 on t2.t1_id = t1.id where {F} and exists (select 1 from t3 where t3.w = t1.a and t3.id < 20))'),
    ('S18', 'select count(*), sum(t2.id), sum(t3.id) from t1 join t2 on t2.t1_id = t1.id join t3 on t3.w = t1.a where {F} and t3.id < 40 and exists (select 1 from d where d.id = t2.v + t3.w)'),
])


def queries():
    out = []
    for t, sql in TEMPL.items():
        for x, xs in EXPR.items():
            if t == 'CTE' and x.startswith('V'):
                continue
            for f, fs in FILT.items():
                out.append(('%s_%s_%s' % (t, x, f), sql.replace('{X}', xs).replace('{F}', fs)))
    for t, sql in PLACE.items():
        for f, fs in FILT.items():
            out.append(('%s_%s' % (t, f), sql.replace('{F}', fs)))
    return out


def isql(args, script):
    p = subprocess.run([os.path.join(ROOT, 'isql.exe'), '-q'] + args, input=script.encode('ascii'), cwd=WORK,
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    return p.stdout.decode('latin-1')


def setup():
    os.makedirs(WORK, exist_ok=True)
    conf = os.path.join(ROOT, 'databases.conf')
    text = open(conf, encoding='ascii', errors='replace').read()
    marker = '# --- rvx aliases ---'
    if marker in text:
        text = text[:text.index(marker)]
    lines = [marker]
    for alias, params in ALIASES.items():
        lines.append('%s = %s' % (alias, dbfile(alias)))
        if params:
            lines += ['{'] + ['\t' + p for p in params] + ['}']
    open(conf, 'w', encoding='ascii', newline='\r\n').write(text.rstrip() + '\n\n' + '\n'.join(lines) + '\n')
    for alias in ALIASES:
        if os.path.exists(dbfile(alias)):
            os.remove(dbfile(alias))
    print(isql([], SETUP)[-600:])
    for alias in ALIASES:
        if alias != 'rx_plain':
            shutil.copyfile(DB, dbfile(alias))


def run(aliases, only=None):
    qs = [q for q in queries() if only is None or re.search(only, q[0])]
    script = ['set heading off;', 'set explain on;']
    for tag, sql in qs:
        script.append("select '@@@ %s' from rdb$database;" % tag)
        script.append(sql + ';')
    script.append("select '@@@ END' from rdb$database;")
    for a in aliases:
        out = isql(['-user', 'SYSDBA', a], '\n'.join(script) + '\n')
        io.open(os.path.join(WORK, a + '.out'), 'w', encoding='latin-1', newline='\n').write(out)
        print(a, len(qs), 'queries,', out.count('Statement failed'), 'failed', flush=True)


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
        # the plan of the next marker statement closes the block
        while plan and ('RDB$DATABASE' in plan[-1] or plan[-1].strip() == 'Select Expression'):
            plan.pop()
        shape = [re.sub(r'\((rows|cost)=[^)]*\)', '', l).rstrip() for l in plan]
        res[tag] = (data, shape, plan)
    return res


def cmp(base, others, verbose):
    b = load(base)
    for o in others:
        x = load(o)
        diff = [t for t in b if t in x and b[t][0] != x[t][0]]
        plans = [t for t in b if t in x and b[t][1] != x[t][1]]
        print('%s vs %s: queries %d, plan differs %d, RESULT DIFFERS %d' % (base, o, len(b), len(plans), len(diff)))
        for t in diff:
            print('   ', t, '|', ' / '.join(b[t][0])[:90], '|', ' / '.join(x[t][0])[:150])
        if verbose:
            print('    plan differs:', ' '.join(plans))


def show(alias, tag):
    r = load(alias)[tag]
    print('==', alias, tag, r[0])
    print('\n'.join(r[2]))


cmd = sys.argv[3]
if cmd == 'setup':
    setup()
elif cmd == 'run':
    run(sys.argv[4].split(',') if len(sys.argv) > 4 and sys.argv[4] != 'all' else list(ALIASES),
        sys.argv[5] if len(sys.argv) > 5 else None)
elif cmd == 'cmp':
    cmp(sys.argv[4], sys.argv[5].split(','), '-v' in sys.argv)
elif cmd == 'show':
    for a in sys.argv[4].split(','):
        show(a, sys.argv[5])
elif cmd == 'sql':
    print(dict(queries())[sys.argv[4]])
elif cmd == 'count':
    print(len(queries()))
