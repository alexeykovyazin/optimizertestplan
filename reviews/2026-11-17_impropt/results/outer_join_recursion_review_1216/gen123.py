"""gen123.py <out file> - writes the test 123."""
import io
import random
import sys


def table_rows(n, seed):
    rnd = random.Random(seed)
    rows = []
    for i in range(1, n + 1):
        a = rnd.choice([None, None, 1, 2, 3, 4, 5])
        b = rnd.choice([None, 1, 1, 2, 3])
        f = rnd.choice([None, None] + list(range(1, 13)))
        rows.append((i, a, b, f))
    return rows


def schema(alias):
    out = ["create database '%s' user SYSDBA;" % alias]
    for t, n in (('t1', 12), ('t2', 10), ('t3', 9), ('t4', 8), ('t5', 7)):
        out.append('create table %s (id int not null primary key, a int, b int, f int);' % t)
    out.append('commit;')
    for t, n in (('t1', 12), ('t2', 10), ('t3', 9), ('t4', 8), ('t5', 7)):
        for r in table_rows(n, t):
            out.append('insert into %s values (%s);' % (t, ', '.join('null' if v is None else str(v) for v in r)))
    out += ['commit;',
            'create index t1_f on t1 (f);', 'create index t2_f on t2 (f);', 'create index t3_a on t3 (a);',
            'create view w1 as select x.id, y.b from t1 x left join t2 y on y.f = x.id;',
            'create view w4 as select id, a, b from t4;',
            'create view w5 as select distinct x.id, x.a from t1 x;',
            'create view w6 as select x.a, count(*) c from t1 x group by x.a;',
            'commit;']
    return out


LJ = 't1 x left join t2 y on y.f = x.id'
RP = '(select x.id, row_number() over (order by x.id) rn from t1 x)'
TU = '(select z.b, count(*) c from t3 z group by z.b)'
D5 = '(select first 5 x.id, y.b from %s order by 1, 2)' % LJ

PLAIN = [
    ('R1', 'select count(*) from %s left join t3 z on z.b = y.b where z.id > 2' % LJ),
    ('R2', 'select count(*) from (%s) join t3 z on z.b = y.b' % LJ),
    ('R3', 'select count(*) from %s left join t3 z on z.b = y.b left join t4 w on w.f = z.id where w.a > 0' % LJ),
    ('R4', 'select count(*) from (%s) join t3 z on z.b = coalesce(y.b, 1)' % LJ),
    ('R5', 'select count(*) from %s d join t3 z on z.b = d.b' % D5),
    ('R6', 'select count(*) from (t1 x full join t2 y on y.f = x.id) join t3 z on z.b = y.b'),
    ('L1', 'select count(*) from %s d where d.b > 0' % D5),
    ('L2', 'select count(*) from (select skip 3 x.id, y.b from %s order by 1, 2) d where d.b > 0' % LJ),
    ('L3', 'select count(*) from (select x.id, y.b from %s order by 1, 2 rows 3 to 8) d where d.b > 0' % LJ),
    ('L4', 'with c as (select first 5 x.id, y.b from %s order by 1, 2) select count(*) from c where c.b > 0' % LJ),
    ('L5', 'select count(*) from (select first 5 d0.* from (select x.id, y.b from %s) d0 order by 1, 2) d '
           'where d.b > 0' % LJ),
    ('L6', 'select count(*) from (select first 5 x.id, y.b from (%s) join t3 q on q.id = x.id order by 1, 2) d '
           'where d.b > 0' % LJ),
    ('L7', 'select count(*) from %s d left join t3 z on z.id = d.id where d.b > 0' % D5),
    ('L8', 'select count(*) from (select first 12 y.id, x.id xid from t1 x full join t2 y on y.f = x.id '
           'order by 1 nulls first, 2 nulls first) d where d.xid > 0 and d.id > 0'),
    ('L9', 'select count(*) from (select first 5 x.id, y.b from %s where y.b > 0 order by 1, 2) d' % LJ),
    ('J1', 'select count(*) from %s rp join t2 u on u.id = rp.id join %s tu on tu.b = u.b' % (RP, TU)),
    ('J2', 'select count(*) from %s rp left join t2 u on u.id = rp.id join %s tu on tu.b = u.b' % (RP, TU)),
    ('J3', 'select count(*) from %s rp join t2 u on u.id = rp.id join %s tu '
           'on tu.b = (select max(q.b) from t4 q where q.id = u.id)' % (RP, TU)),
]

TE = [
    ('V1', 'select count(*) from (select distinct x.id, y.b from %s) d join w4 v on d.id = v.b' % LJ),
    ('V2', 'select count(*) from (select x.id, count(*) c from t1 x group by x.id) d join w4 v on d.id = v.b'),
    ('V3', 'select count(*) from w5 d join w4 v on d.id = v.b'),
    ('V4', 'select count(*) from w6 d join w4 v on d.a = v.b'),
    ('V5', 'select count(*) from w1 d join w4 v on d.id = v.b'),
    ('V6', 'select count(*) from w1 d join w1 v on d.id = v.b'),
    ('V7', 'select count(*) from w4 v join w1 d on d.id = v.b'),
]

HEAD = """-- Test 123: the review of the note 4.126 (the condition of an inner join turns the left join below it
-- into an inner one) and the fixes of the note 4.127.
--
-- Five small tables T1 - T5 (7 - 12 rows, with NULLs and with keys that have no pair). The alias
-- "tstrv24" has no parameters, the alias "tstrv24te" has TableExpressionJoinByCost = true.
--
-- Every case prints its tag and the COUNT of its query under the explained plan. show123.py in
-- results/outer_join_recursion_review_1216 prints every case with the number of the outer joins of its
-- plan and fails when the COUNT or that number is wrong; for the cases J it counts the inner hash
-- joins too.
--
-- The rule of the note 4.126 (the number of the outer joins before 4.126 is in brackets):
--   R1 - two left joins, the WHERE rejects the NULLs of the last table: no outer join is left (1);
--   R2 - a left join under an inner join, the ON of the inner join rejects the NULLs of the left
--        join: no outer join (1);
--   R3 - three left joins under one WHERE: no outer join (2);
--   R4 - the ON of the inner join is tolerant to NULLs (COALESCE): the left join stays, 1;
--   R5 - a limit of a derived table stands between the left join and the ON: the left join stays, 1;
--   R6 - a FULL join under an inner join is not touched by the rule: 1 full join.
--
-- A limit between a left join and a WHERE above it (the item 1 of the note 4.127). The left join is
-- below FIRST, SKIP or ROWS of a derived table or a CTE, the WHERE of the query above rejects its
-- NULLs. The limit counts the rows of the left join, so the left join must stay (the COUNT of the
-- build before the fix is in brackets; the same error is in Firebird 5.0):
--   L1 - FIRST 5: 4 (5);                      L2 - SKIP 3: 7 (6);
--   L3 - ROWS 3 TO 8: 4 (6);                  L4 - a CTE with FIRST 5: 4 (5);
--   L5 - FIRST over a derived table of the left join: 4 (5);
--   L6 - an inner join over the left join below FIRST: 4 (5);
--   L7 - the derived table with FIRST is the outer side of one more left join: 4 (5);
--   L8 - a FULL join below FIRST 12, the WHERE rejects the NULLs of both its sides: 7 (10);
--   L9 - a control: the WHERE is below the limit, in the same query. The left join is converted,
--        no outer join, 5.
--
-- Two table expressions joined through a table (the item 3 of the note 4.127). A window RP, an
-- aggregate TU and the table U between them: U reads RP by its primary key, an equality joins U
-- with TU. The plan was a nested loop RP, TU, U - the aggregate was computed again for every row
-- of the window. Now TU is joined by a hash join after RP and U:
--   J1 - written with inner joins: 1 inner hash join (0 before the fix);
--   J2 - RP left join U, the rule of the note 4.126 makes it inner: 1 inner hash join, no outer
--        join (0 inner hash joins on the top of the branch; an outer join before 4.126);
--   J3 - a control: the key of TU is a sub-query, it can't be a key of the hash join of the two
--        rivers. The plan stays a nested loop: 0 inner hash joins.
--
-- A table expression and a view written after it (the item 2 of the note 4.127), the alias with
-- TableExpressionJoinByCost. The copy of the join condition got its pass1 before the view was
-- expanded, the server process stopped with an access violation in V1 - V6:
--   V1 - a derived table with DISTINCT joined to a view;   V2 - a derived table with GROUP BY;
--   V3 - a view with DISTINCT;   V4 - a view with GROUP BY;   V5 - a view with a left join;
--   V6 - two references to the view with a left join;
--   V7 - a control: the plain view is written first.
set bail on;
"""


def cases(items):
    out = ['set heading off;', 'set explain on;']
    for tag, sql in items:
        out.append("select '%s', q.c from (%s) q (c);" % (tag, sql))
    out.append('set explain off;')
    return out


text = HEAD + '\n'.join(schema('tstrv24') + cases(PLAIN) + ['commit;'] + schema('tstrv24te') + cases(TE)) + '\n'
io.open(sys.argv[1], 'w', encoding='ascii', newline='\n').write(text)
print(len(PLAIN) + len(TE), 'cases')

if len(sys.argv) > 2:
    # the queries alone, for a control run through an alias with OuterJoinConversion = false
    out = ['set heading off;'] + ["select '%s', q.c from (%s) q (c);" % c for c in PLAIN + TE]
    io.open(sys.argv[2], 'w', encoding='ascii', newline='\n').write('\n'.join(out) + '\n')
