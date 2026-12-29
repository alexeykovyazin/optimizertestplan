# Extra checks of the plan variants on a server: trace plan, rights through a view, update conflict restart.
# python extra131.py   (server root pl_new, port 3497, OptionalParameterPlans = 8)
import sys, os, shutil, time, threading, secrets, re
sys.path.insert(0, r'D:\claude_work\beta2027r2\local'); os.chdir(r'D:\claude_work\beta2027r2\local')
import b27, fbenv
W = 'D:/claude_work/optparam/'; PORT = 3497
t = open('D:/claude_work/beta2027r2/r18/base.conf').read().replace('3494', str(PORT)) + '\nOptionalParameterPlans = 8\n'
open('out/opv_%d.conf' % PORT, 'w').write(t)
shutil.copy(W + 'T_IO.FDB', W + 't_x.fdb')
b27.ARMS['T'] = (W + 'pl_new', 'out/opv_%d.conf' % PORT, PORT); srv = b27.Server('T').start()
fbenv.ensure_client()
from firebird.driver import connect, connect_server, tpb, Isolation
DB = 'inet://localhost:%d/%st_x.fdb' % (PORT, W)
res = []
def ok(name, cond, info=''):
    res.append(cond); print(('OK   ' if cond else 'FAIL ') + name, info)
Q = "select count(*) from t where (? is null or f1 = ?) and (? is null or f2 = ?) and (? is null or f3 = ?)"
try:
    con = connect(DB, user=fbenv.FB_USER, password=fbenv.FB_PASSWORD, charset='UTF8')
    # ---- 1. trace
    cfg = "database\n{\n enabled = true\n log_statement_finish = true\n print_plan = true\n time_threshold = 0\n}\n"
    s1 = connect_server('localhost/%d' % PORT, user=fbenv.FB_USER, password=fbenv.FB_PASSWORD)
    s2 = connect_server('localhost/%d' % PORT, user=fbenv.FB_USER, password=fbenv.FB_PASSWORD)
    sid = s1.trace.start(config=cfg, name='opv'); lines = []
    def rd():
        try:
            while True:
                l = s1.readline()
                if l is None: break
                lines.append(l)
        except Exception as e: lines.append('READ END ' + str(e)[:80])
    th = threading.Thread(target=rd, daemon=True); th.start(); time.sleep(1)
    cur = con.cursor(); st = cur.prepare(Q)
    sets = [(None,) * 6, (None, None, None, None, 155, 155), (5, 5, None, None, None, None), (None, None, 5, 5, 155, 155)]
    for p in sets:
        c2 = con.cursor(); c2.execute(st, p); c2.fetchall(); c2.close()
    con.commit(); time.sleep(2); s2.trace.stop(session_id=sid); th.join(10)
    txt = '\n'.join(lines); plans = re.findall(r'PLAN \(.*\)', txt)
    mine = [p for p in plans if 'T ' in p and 'RDB$' not in p and 'MON$' not in p]
    print('   trace plans:', mine)
    ok('trace: all NULL -> NATURAL only', 'PLAN (T NATURAL)' in mine)
    ok('trace: f3 only -> T_F3 only', 'PLAN (T INDEX (T_F3))' in mine)
    ok('trace: f1 only -> T_F1 only', 'PLAN (T INDEX (T_F1))' in mine)
    st.free(); cur.close()
    # ---- 2. rights through a view
    pw = secrets.token_hex(8); c = con.cursor()
    for s in ("create or alter user U131 password '%s'" % pw, "recreate view v131 as select id, f1, f2, f3 from t", "grant select on v131 to user U131"):
        c.execute(s); con.commit()
    cu = connect(DB, user='U131', password=pw, charset='UTF8'); k = cu.cursor()
    try: k.execute(Q, (None,) * 6); k.fetchall(); ok('user without rights on T: error', False)
    except Exception as e: ok('user without rights on T: error', 'no permission' in str(e).lower(), str(e).split('\n')[-1][:70])
    QV = Q.replace(' from t ', ' from v131 ')
    for p in sets:
        k = cu.cursor(); k.execute(QV, p); n = k.fetchall()[0][0]; k.close()
        c.execute(Q.replace('? is null', 'cast(? as int) is null').replace(' from t ', ' from t /* control */ '), p); n0 = c.fetchall()[0][0]
        ok('view, user U131, parameters %s' % (p,), n == n0, '%d / %d' % (n, n0))
    # the variant is really used by U131: plan in MON$STATEMENTS while the cursor is open
    k = cu.cursor(); k.execute("select id from v131 where (? is null or f1 = ?) and (? is null or f2 = ?)", (None, None, 5, 5)); k.fetchone()
    t2 = cu.transaction_manager(); t2.begin(); m = t2.cursor()
    m.execute("select mon$explained_plan from mon$statements where mon$state <> 0 and mon$sql_text starting with 'select id from v131'")
    pl = ' '.join(str(r[0]) for r in m.fetchall()); t2.commit(); k.close()
    ok('view, user U131: variant plan in MON$STATEMENTS', 'T_F2' in pl and 'T_F1' not in pl, re.sub(r'\s+', ' ', pl)[:160])
    cu.commit(); cu.close(); con.commit()
    # ---- 3. update conflict restart (READ COMMITTED READ CONSISTENCY)
    c.execute("select count(*), min(id) from t where f3 = 155"); n155, x = c.fetchone()
    c.execute("select first 1 id from t where f3 = 156"); y = c.fetchone()[0]
    c.execute("select count(*) from t where d >= 100000"); before = c.fetchone()[0]; con.commit()
    ca = connect(DB, user=fbenv.FB_USER, password=fbenv.FB_PASSWORD, charset='UTF8'); ka = ca.cursor()
    ka.execute("update t set f2 = f2 where id = ?", (x,)); ka.execute("update t set f3 = 155 where id = ?", (y,))
    cb = connect(DB, user=fbenv.FB_USER, password=fbenv.FB_PASSWORD, charset='UTF8')
    cb.begin(tpb(isolation=Isolation.READ_COMMITTED_READ_CONSISTENCY, lock_timeout=-1)); out = {}
    def upd():
        kb = cb.cursor()
        try: kb.execute("update t set d = d + 100000 where (? is null or f1 = ?) and (? is null or f3 = ?)", (None, None, 155, 155)); out['n'] = kb.affected_rows
        except Exception as e: out['e'] = str(e)[:200]
    tb = threading.Thread(target=upd); tb.start(); time.sleep(2); waiting = tb.is_alive()
    ca.commit(); tb.join(60)
    ok('restart: the UPDATE waited for the other transaction', waiting)
    ok('restart: rows changed = old rows + the new row', out.get('n') == n155 + 1, '%s, expected %d %s' % (out.get('n'), n155 + 1, out.get('e', '')))
    kb = cb.cursor(); kb.execute("select count(*) from t where d >= 100000 and f3 = 155"); n = kb.fetchone()[0]; cb.rollback()
    ok('restart: rows with the new value', n - before == n155 + 1, '%d' % (n - before))
    ca.close(); cb.close()
    c.execute("drop user U131"); con.commit(); con.close()
finally:
    for x in ('s1', 's2'):
        try: globals()[x].close()
        except Exception: pass
    srv.stop()
print('checks', len(res), 'failed', res.count(False))
