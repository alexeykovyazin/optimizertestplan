"""pagecopy_mt_10_limbo.py <root> <db file> [key=value ...] - MT-10 of PAGE-COPY-MT-TEST-PLAN-2026-12-20.md:
transactions in limbo.

Each cycle: a process L (role=l) changes 100 records of table LT in one transaction (transfers: the sum does
not change), makes the 2PC prepare (without a description) and ends without commit or rollback: the
transaction is in limbo. Classic (several processes can open the database): the readers read while L is still
connected (phase "connected"), then L ends. Super (embedded Super opens the file only in one process): L runs
while this process has no connection. Then the readers read (phase "limbo"); the limbo transaction is resolved
by gfix (commit in even cycles, rollback in odd) and the readers read again ("resolved").
Readers: SN, RCC, RCV, RCN, each with WAIT and a lock time-out of 2 s and with NO WAIT; full scan, index range
of the changed records, single record. Each reader makes a fixed number of reads per phase: the result or the
error of each read is an "exact" line (oracle O5: equal with the copy off and on). Oracle O1: the sum of the
table never changes, and after "resolved" the changed records show the commit or the rollback.
Options: cycles, reads (per reader and phase), rows, page_size, create. Internal: role=l, cycle=N."""
import os
import subprocess
import sys
import threading
import time

import pagecopy_mt_common as mt

root, db, opt = mt.parse_args(sys.argv, {"seconds": 0.0, "cycles": 4, "reads": 3, "rows": 20000, "page_size": 8192,
                                         "create": 1, "role": "p", "cycle": 0})
mt.init(root)
HOT0, HOT1 = 1000, 1099


def role_l():
    c = mt.connect(db)
    tm = c.main_transaction
    tm.begin(tpb=mt.tpb("RCC"))
    k = c.cursor()
    d = 3 + opt["cycle"]
    k.execute("update lt set amount = amount - ?, ver = ver + 1 where id between ? and ? and mod(id, 2) = 0",
              (d, HOT0, HOT1))
    k.execute("update lt set amount = amount + ?, ver = ver + 1 where id between ? and ? and mod(id, 2) = 1",
              (d, HOT0, HOT1))
    tm._tra.prepare(None)            # noqa: SLF001 - 2PC prepare of this transaction, no description
    print("PREPARED %d" % d, flush=True)
    sys.stdin.readline()             # Classic: wait while the readers read the "connected" phase
    os._exit(0)                      # no commit, no rollback, no detach: the transaction stays in limbo


if opt["role"] == "l":
    role_l()

rep = mt.Report("MT-10", opt)
classic = "classic" in open(os.path.join(root, "firebird.conf"), encoding="utf-8", errors="replace").read().lower() \
    .replace(" ", "").split("servermode=")[-1][:7]
rep.info["classic"] = classic
if opt["create"]:
    mt.create_db(db, opt["page_size"])
    con = mt.connect(db)
    cur = con.cursor()
    cur.execute("create table lt (id integer not null, amount bigint, ver integer, pad varchar(200), "
                "constraint lt_pk primary key (id))")
    con.commit()
    cur.execute("""execute block as declare i integer = 0;
    begin
      while (i < %d) do
      begin
        insert into lt values (:i, 1000, 0, lpad('', 150, uuid_to_char(gen_uuid())));
        i = i + 1;
      end
    end""" % opt["rows"])
    con.commit()
    con.close()
TOTAL = 1000 * opt["rows"]
QUERIES = [
    ("full", "select count(*), sum(amount) from lt", ()),
    ("range", "select count(*), sum(amount), sum(ver) from lt where id between ? and ? plan (lt index (lt_pk))",
     (HOT0 - 20, HOT1 + 20)),
    ("one", "select amount, ver from lt where id = ?", (HOT0 + 2,)),
]
READERS = [(iso, lt) for iso in ("SN", "RCC", "RCV", "RCN") for lt in (2, 0)]


def error_class(exc):
    text = str(exc).lower()
    for key in ("limbo", "lock time-out", "deadlock", "lock conflict", "update conflict"):
        if key in text:
            return key
    return "other: " + str(exc).splitlines()[0][:80]


def read_phase(cycle, phase):
    """Every reader in its own thread, each query `reads` times; results go to the exact lines."""
    lines = {}

    def reader(n, iso, lock_timeout):
        c = mt.connect(db)
        k = c.cursor()
        out = []
        for i in range(opt["reads"]):
            for name, sql, params in QUERIES:
                try:
                    c.begin(tpb=mt.tpb(iso, lock_timeout))
                    k.execute(sql, params)
                    row = tuple(k.fetchone())
                    c.commit()
                    out.append("%s %s" % (name, row))
                    if name == "full" and row != (opt["rows"], TOTAL):
                        rep.violation("O1 total", (cycle, phase, iso, lock_timeout, row))
                except Exception as exc:     # noqa: BLE001
                    out.append("%s ERROR %s" % (name, error_class(exc)))
                    if c.main_transaction.is_active():
                        c.rollback()
                rep.count("reads")
        c.close()
        lines[n] = out

    targets = [(mt.guarded(rep, "reader")(reader), (n, iso, lt)) for n, (iso, lt) in enumerate(READERS)]
    mt.run_threads(targets)
    for n, (iso, lt) in enumerate(READERS):
        for x in lines.get(n, ["missing"]):
            rep.exact.append("c%d %s %s/%s %s" % (cycle, phase, iso, "nowait" if lt == 0 else "wait2", x))


def start_l(cycle):
    env = dict(os.environ)
    p = subprocess.Popen([sys.executable, "-u", os.path.abspath(__file__), root, db, "role=l", "cycle=%d" % cycle],
                         env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    line = p.stdout.readline()
    if not line.startswith("PREPARED"):
        rep.violation("L did not prepare", (line, p.stderr.read()[-500:]))
        return None, 0
    return p, int(line.split()[1])


def end_l(p):
    p.stdin.write("\n")
    p.stdin.flush()
    p.wait(timeout=60)


for cycle in range(opt["cycles"]):
    if classic:
        p, d = start_l(cycle)
        if p is None:
            break
        read_phase(cycle, "connected")
        end_l(p)
    else:
        p, d = start_l(cycle)
        if p is None:
            break
        end_l(p)
    read_phase(cycle, "limbo")
    # the driver has no limbo service calls: gfix (no connection of this process is open now)
    g = subprocess.run([mt.tool("gfix"), "-list", "-user", mt.DB_USER, db], capture_output=True, text=True)
    ids = [line for line in (g.stdout + g.stderr).splitlines() if "limbo" in line.lower() and "transaction" in line.lower()]
    rep.exact.append("c%d limbo transactions: %d" % (cycle, len(ids)))
    g = subprocess.run([mt.tool("gfix"), "-commit" if cycle % 2 == 0 else "-rollback", "all", "-user", mt.DB_USER, db],
                       capture_output=True, text=True)
    if g.returncode:
        rep.violation("gfix resolve", (g.stdout + g.stderr)[-300:])
    if len(ids) != 1:
        rep.violation("limbo count", (cycle, ids))
    rep.count("cycles")
    read_phase(cycle, "resolved")
    c = mt.connect(db)
    k = c.cursor()
    k.execute("select amount from lt where id = ?", (HOT0,))
    amount = k.fetchone()[0]
    c.commit()
    c.close()
    expected_change = -d if cycle % 2 == 0 else 0
    rep.info.setdefault("hot0", []).append(amount)
    if cycle == 0 and amount != 1000 + expected_change:
        rep.violation("O1 resolved", (cycle, amount, expected_change))

rep.finish(require={"cycles": opt["cycles"]})
