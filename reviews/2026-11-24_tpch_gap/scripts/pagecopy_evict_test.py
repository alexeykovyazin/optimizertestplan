"""pagecopy_evict_test.py <firebird root> <database made by pagecopy_demo.py> [mode] [cursors] [rounds]
Many open cursors of one connection read CHILD in turn (more cursors than buffers in the copy cache), and the same
transaction changes records ahead of them. Between the fetches a prepared range query reads the changed rows.
Prints one digest of everything that was read: it must be equal with FB_PAGE_COPY=0 and without it.
mode: SN (default), RCC, RCV, RCN."""
import hashlib
import os
import sys

sys.path.insert(0, os.environ.get("PAGECOPY_SCRIPTS", "."))
import pagecopy_mt_common as c

root, db = sys.argv[1], sys.argv[2]
mode = sys.argv[3] if len(sys.argv) > 3 else "SN"
ncur = int(sys.argv[4]) if len(sys.argv) > 4 else 100
rounds = int(sys.argv[5]) if len(sys.argv) > 5 else 200
c.init(root)
con = c.connect(db)
con.begin(c.tpb(mode))
h = hashlib.sha1()
rows = 0
curs = []
for i in range(ncur):
    cur = con.cursor()
    cur.execute("select id, qty, note from child")
    curs.append(cur)
rng = con.cursor()
rng.prepare("select id, note from child where id between ? and ?")
ps = rng.prepare("select id, note from child where id between ? and ?")
upd = con.cursor()
for r in range(rounds):
    for i, cur in enumerate(curs):
        for row in cur.fetchmany((i % 7 + 1) * 37):
            h.update(repr((i, row)).encode())
            rows += 1
    x = (r * 7919) % 150000 + 30
    for row in rng.execute(ps, (x - 20, x + 20)).fetchall():
        h.update(repr(row).encode())
    upd.execute("update child set note = ? where id = ?", ("r%d" % r, x))
    if r % 5 == 0:
        upd.execute("delete from child where id = ?", (x + 3,))
    if r % 7 == 0:
        upd.execute("insert into child (id, parent_id, line, qty, price, note) values (?, 1, 9, 1, 1, 'new')",
                    (3000000 + r,))
    for row in rng.execute(ps, (x - 20, x + 20)).fetchall():
        h.update(repr(row).encode())
        rows += 1
for cur in curs:
    cur.close()
con.rollback()
con.close()
print("mode %s copy %s cursors %d rounds %d rows %d digest %s" % (mode, c.build_tag(), ncur, rounds, rows, h.hexdigest()))
sys.stdout.flush()
os._exit(0)   # the embedded engine of the base build can hang at process exit after this test
