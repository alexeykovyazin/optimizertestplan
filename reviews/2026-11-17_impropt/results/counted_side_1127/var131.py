# Test of the plan variants by the NULL state of the parameters (OptionalParameterPlans).
# python var131.py <engine root>
# Aliases of the engine root: tb (limit 8), tb0 (switched off), tb3 (limit 3); three copies of one database.
import sys, os, itertools, random, struct
from firebird.driver import connect, driver_config, DbInfoCode

eng = sys.argv[1]
driver_config.fb_client_library.value = os.path.join(eng, 'fbclient.dll')
os.environ['ISC_USER'] = 'SYSDBA'
con = connect('tb'); con0 = connect('tb0'); con3 = connect('tb3')
fails = []

def check(name, ok, text=''):
    print(f"{'OK  ' if ok else 'FAIL'} {name} {text}")
    if not ok:
        fails.append(name)

def fetches(c):
    return c.info.get_info(DbInfoCode.FETCHES)

cursors = []
def prep(c, sql):
    # the cursor stays alive; the statement is freed by the test (the driver fails when
    # it frees a statement of a lost cursor at garbage collection)
    k = c.cursor(); cursors.append(k)
    return k.prepare(sql)

def execute(c, st, params):
    cur = c.cursor()
    f0 = fetches(c)
    cur.execute(st, params)
    rows = cur.fetchall()
    f1 = fetches(c)
    cur.close()
    return rows, f1 - f0

def full_sql(head, conds, tail=''):
    where = ' and '.join(f"(? is null or {c} = ?)" for c in conds)
    return f"{head} where {where}{tail}"

def simple_sql(head, conds, values, tail=''):
    used = [c for c, v in zip(conds, values) if v is not None]
    where = (' where ' + ' and '.join(f"{c} = ?" for c in used)) if used else ''
    return f"{head}{where}{tail}"

def full_params(values):
    return tuple(x for v in values for x in (v, v))

def simple_params(values):
    return tuple(v for v in values if v is not None)

def masks(values):
    for bits in itertools.product((False, True), repeat=len(values)):
        yield tuple(v if b else None for v, b in zip(values, bits))

def name_of(conds, values):
    return ','.join(f"{c}={v}" for c, v in zip(conds, values) if v is not None) or 'all NULL'

# ---- 1, 2, 3: every mask of a statement: result, plan, fetches

def all_masks(title, head, conds, values, tail='', plans_equal=True):
    print(f"\n== {title}\n   {full_sql(head, conds, tail)}")
    st = prep(con, full_sql(head, conds, tail))
    st0 = prep(con0, full_sql(head, conds, tail))
    general = st.plan
    check('plan after prepare is the general plan', general == st0.plan, general)
    for v in masks(values):
        execute(con, st, full_params(v))          # the first execution compiles the variant
        # the client keeps the plan text it asked for once, so the plan of the variant
        # is read from a new statement handle, after its execution
        stv = prep(con, full_sql(head, conds, tail))
        rows, f = execute(con, stv, full_params(v))
        rows0, f0 = execute(con0, st0, full_params(v))
        sst = prep(con, simple_sql(head, conds, v, tail))
        srows, sf = execute(con, sst, simple_params(v))
        plan, splan = stv.plan, sst.plan
        stv.free(); sst.free()
        ok = rows == rows0 == srows and (plan == splan or not plans_equal)
        check(f"{name_of(conds, v):32s}", ok,
              f"rows={len(rows)} first={rows[0] if rows else None} fetches general={f0} variant={f} simple={sf}\n"
              f"        variant {plan}" + ('' if plan == splan else f"\n        simple  {splan}"))
    # the same statement text again: the statement comes from the cache, its plan is the general plan
    st2 = prep(con, full_sql(head, conds, tail))
    check('plan after a new prepare is the general plan', st2.plan == general)
    check('plan asked before the execution stays the general plan in the client', st.plan == general)
    st.free(); st0.free(); st2.free()

all_masks('1. three optional conditions', 'select count(*), sum(id) from t', ['f1', 'f2', 'f3'], [285, 5, 1685])
all_masks('2. join M and T', 'select count(*), sum(t.id) from m join t on t.f1 = m.id', ['m.id', 't.f3', 't.d'], [285, 1685, 7])
all_masks('3. FIRST 10 ... ORDER BY ID', 'select first 10 id from t', ['f3', 'f2'], [155, 5], ' order by id')
all_masks('3b. FIRST 10 ... ORDER BY F3 DESC', 'select first 10 id, f3 from t', ['f1', 'd'], [285, 7], ' order by f3 desc, id')

# ---- 4: limit of the variants (alias tb3: three variants)

print("\n== 4. limit of three variants")
head, conds, values = 'select count(*), sum(id) from t', ['f1', 'f2', 'f3'], [285, 5, 1685]
st = prep(con3, full_sql(head, conds)); st0 = prep(con0, full_sql(head, conds))
general = st.plan; plans = []
for round_ in range(2):
    for v in masks(values):
        rows, f = execute(con3, st, full_params(v)); rows0, f0 = execute(con0, st0, full_params(v))
        stv = prep(con3, full_sql(head, conds)); execute(con3, stv, full_params(v)); plans.append(stv.plan); stv.free()
        check(f"round {round_} {name_of(conds, v):24s}", rows == rows0, f"fetches general={f0} got={f} plan {'general' if plans[-1] == general else 'variant'}")
check('three variants, the other masks use the general plan', [p == general for p in plans[:8]] == [False] * 3 + [True] * 5 and plans[:8] == plans[8:])
st.free(); st0.free()

# ---- 5: UPDATE and DELETE

print("\n== 5. UPDATE and DELETE")
for sql in ("update t set d = d where (? is null or f3 = ?) and (? is null or f1 = ?)",
            "delete from t where (? is null or f3 = ?) and (? is null or f1 = ?) and id < 50000"):
    st = prep(con, sql); st0 = prep(con0, sql)
    for v in masks([1685, 285]):
        res = []
        for c, s in ((con, st), (con0, st0)):
            cur = c.cursor(); f0 = fetches(c); cur.execute(s, full_params(v)); res.append((cur.affected_rows, fetches(c) - f0)); cur.close()
        con.rollback(); con0.rollback()
        check(f"{sql[:6]} {name_of(['f3', 'f1'], v):20s}", res[0][0] == res[1][0], f"rows={res[0][0]} fetches general={res[1][1]} variant={res[0][1]}")
    st.free(); st0.free()

# ---- 6: one prepared statement, the cursor is closed before its end, then another mask

print("\n== 6. cursor closed early, then another mask")
sql = "select id from t where (? is null or f3 = ?) order by id"
st = prep(con, sql); st0 = prep(con0, sql)
got = []
for c, s in ((con, st), (con0, st0)):
    part = []
    for p in ((None, None), (155, 155), (None, None), (7, 7)):
        cur = c.cursor(); cur.execute(s, p); part.append(cur.fetchmany(5)); cur.close()
    got.append(part)
check('four executions with early close', got[0] == got[1], str(got[0][1]))
st.free(); st0.free()

# ---- 7: execution, then a batch with other masks on the same statement

print("\n== 7. execution, then a batch on the same statement")
def batch_test(c):
    cur = c.cursor()
    cur.execute("recreate table blog (k int, n bigint)"); c.commit()
    st = cur.prepare("insert into blog (k, n) select ?, count(*) from t where (? is null or f3 = ?) and (? is null or f1 = ?)")
    cur.execute(st, (1, None, None, None, None))            # variant: both NULL
    cur.execute(st, (2, 155, 155, None, None))              # variant: F3 only
    meta = st._in_meta
    length = meta.get_message_length()
    def message(k, values):
        buf = bytearray(length)
        for i, v in enumerate((k,) + full_params(values)):
            struct.pack_into('h', buf, meta.get_null_offset(i), -1 if v is None else 0)
            if v is not None:
                struct.pack_into('i', buf, meta.get_offset(i), v)
        return bytes(buf)
    batch = st._istmt.create_batch(meta, b'')
    for k, v in ((3, (None, 285)), (4, (155, None)), (5, (None, None)), (6, (155, 285)), (7, (4155, 285))):
        batch.add(1, message(k, v))
    state = batch.execute(c.main_transaction._tra)
    cur.execute(st, (8, None, None, 285, 285))              # after the batch: a variant again
    cur.execute("select k, n from blog order by k")
    rows = cur.fetchall(); st.free(); c.rollback(); cur.close()
    return rows
try:
    b, b0 = batch_test(con), batch_test(con0)
    check('rows of the executions and of the batch', b == b0 and len(b) == 8, str(b))
except Exception as e:
    check('batch', False, repr(e))

# ---- 9: EXECUTE STATEMENT with parameters from PSQL

print("\n== 9. EXECUTE STATEMENT with parameters")
sql = """execute block (a int = ?, b int = ?) returns (n bigint, s bigint) as begin
  execute statement ('select count(*), sum(t.id) from m join t on t.f1 = m.id where (? is null or m.id = ?) and (? is null or t.f3 = ?)')
    (:a, :a, :b, :b) into :n, :s; suspend; end"""
st = prep(con, sql); st0 = prep(con0, sql)
for v in masks([285, 1685]):
    rows, f = execute(con, st, v); rows0, f0 = execute(con0, st0, v)
    check(f"{name_of(['m.id', 't.f3'], v):24s}", rows == rows0, f"{rows[0]} fetches general={f0} variant={f}")
st.free(); st0.free()

# ---- 11, 12: other forms of the guard

print("\n== 11, 12. other forms of the guard")
forms = [
    ("IS NOT NULL AND ... OR IS NULL", "select count(*), sum(id) from t where ((? is not null and f3 = ?) or (? is null))", lambda v: (v, v, v)),
    ("guard below NOT", "select count(*), sum(id) from t where (not (? is not null) or f3 = ?)", lambda v: (v, v)),
    ("NOT of the whole condition", "select count(*), sum(id) from t where not (? is not null and f3 <> ?)", lambda v: (v, v)),
    ("guard with CAST", "select count(*), sum(id) from t where (cast(? as int) is null or f3 = ?)", lambda v: (v, v)),
    ("sub-query", "select count(*), sum(id) from t where d = 7 and exists (select 1 from m where m.id = t.f1 and (? is null or m.id = ?))", lambda v: (v, v)),
    ("ON of a left join", "select count(*), sum(t.id) from m left join t on t.f1 = m.id and (? is null or t.f3 = ?) where m.id < 20", lambda v: (v, v)),
    ("derived table", "select count(*), sum(x.id) from (select id, f3 from t where (? is null or f1 = ?)) x where (? is null or x.f3 = ?)", lambda v: (v, v, v, v)),
    ("union", "select count(*), sum(id) from (select id from t where (? is null or f3 = ?) union all select id from m where (? is null or id = ?)) x", lambda v: (v, v, v, v)),
    ("top level IS NOT NULL AND", "select count(*), sum(id) from t where ? is not null and f3 = ?", lambda v: (v, v)),
    ("OR of two guarded parts, both false", "select count(*), sum(id) from t where (? is not null and f3 = ?) or (? is not null and f2 = ?)", lambda v: (v, v, v, v)),
    ("guard with a column", "select count(*), sum(id) from t where (? is null or f3 = ?) and (f2 is null or f2 = ?)", lambda v: (v, v, 5)),
    ("three operands", "select count(*), sum(id) from t where (? is null or f3 = ? or f1 = ?)", lambda v: (v, v, 285)),
    ("value test, no guard", "select count(*), sum(id) from t where (? = 0 or f3 = ?)", lambda v: (0 if v is None else 1, v)),
    ("HAVING", "select count(*), sum(c) from (select f2, count(*) c from t group by f2 having (? is null or f2 = ?)) x", lambda v: (v, v)),
]
for title, sql, par in forms:
    st = prep(con, sql); st0 = prep(con0, sql)
    out = []
    ok = True
    for v in (None, 285, None, 1685, 285):
        rows, f = execute(con, st, par(v)); rows0, f0 = execute(con0, st0, par(v))
        ok = ok and rows == rows0
        out.append(f"{v}: {rows[0][0]} ({f0}/{f})")
    check(f"{title:36s}", ok, '  '.join(out))
    st.free(); st0.free()

# ---- 8: DDL for an object that a variant uses

print("\n== 8. DDL")
def ddl_test(c, alias):
    out = []
    cur = c.cursor()
    cur.execute("recreate table nn (a int not null, b int)"); c.commit()
    cur.execute("insert into nn select id, f3 from t where id < 2000"); c.commit()
    cur.execute("create index nn_b on nn (b)"); c.commit()
    sql = "select count(*) from nn where (? is null or b = ?) and (a is null or a < 100)"
    st = cur.prepare(sql)
    for p in ((None, None), (31, 31)):
        cur.execute(st, p); out.append(cur.fetchall()[0][0])
    st.free()
    c.commit()
    c2 = connect(alias); k = c2.cursor()
    try:
        k.execute("drop index nn_b"); c2.commit(); out.append('index dropped')
    except Exception as e:
        out.append('drop index: ' + str(e).split('\n')[0]); c2.rollback()
    try:
        k.execute("alter table nn alter a drop not null"); c2.commit()
        k.execute("insert into nn values (null, 31)"); c2.commit(); out.append('not null dropped')
    except Exception as e:
        out.append('alter: ' + str(e).split('\n')[0]); c2.rollback()
    c2.close()
    st = cur.prepare(sql)
    for p in ((None, None), (31, 31)):
        cur.execute(st, p); out.append(cur.fetchall()[0][0])
    st.free(); c.commit(); cur.close()
    return out
try:
    d, d0 = ddl_test(con, 'tb'), ddl_test(con0, 'tb0')
    check('results before and after the DDL', d == d0, str(d))
except Exception as e:
    check('DDL', False, repr(e))

# ---- B4: many executions with changing masks; memory of the attachment

print("\n== load: changing masks")
def memory(c):
    cur = c.cursor(); cur.execute("select m.mon$memory_used from mon$attachments a join mon$memory_usage m on m.mon$stat_id = a.mon$stat_id where a.mon$attachment_id = current_connection")
    r = cur.fetchall()[0][0]; cur.close(); c.commit(); return r
random.seed(131)
specs = [('select count(*), sum(id) from t', ['f1', 'f2', 'f3'], [285, 5, 1685]),
         ('select count(*), sum(t.id) from m join t on t.f1 = m.id', ['m.id', 't.f3', 't.d'], [285, 1685, 7]),
         ('select count(*), sum(id) from t', ['f3', 'd', 'f1', 'f2'], [1685, 7, 285, 5])]
expected = {}
for i, (head, conds, values) in enumerate(specs):
    s0 = prep(con0, full_sql(head, conds))
    for v in masks(values):
        expected[i, v] = execute(con0, s0, full_params(v))[0]
    s0.free()
stmts = [prep(con, full_sql(h, c)) for h, c, v in specs]
mem = []
bad = 0
allmasks = [list(masks(v)) for h, c, v in specs]
for n in range(6000):
    i = random.randrange(len(specs))
    v = random.choice(allmasks[i])
    if n % 40 == 0:      # a new prepare of the same text takes the statement from the cache
        stmts[i].free(); stmts[i] = prep(con, full_sql(specs[i][0], specs[i][1]))
    if execute(con, stmts[i], full_params(v))[0] != expected[i, v]:
        bad += 1
    if n % 1000 == 999:
        con.commit(); mem.append(memory(con))
check('6000 executions, 3 statements, random masks', bad == 0, f"wrong results={bad} memory of the attachment after every 1000: {mem}")
check('memory does not grow', mem[-1] <= mem[1] * 1.05)

print('\nFAILED: ' + ', '.join(fails) if fails else '\nALL PASSED')
sys.stdout.flush(); os._exit(0)
