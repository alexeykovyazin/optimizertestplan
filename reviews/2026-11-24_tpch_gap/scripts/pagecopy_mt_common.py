"""pagecopy_mt_common.py - common code of the multi-threaded tests of the data page copy
(PAGE-COPY-MT-TEST-PLAN-2026-12-20.md in the parent folder).

A test script calls init() first (before it imports firebird.driver), then uses:
  create_db(), connect(), TPB constants, page_copy_stats(), Report, check_db(), stop_time().
Every test prints one line "RESULT {json}" at the end and exits with 0 (pass) or 1 (fail).
The copy is on unless FB_PAGE_COPY=0; FB_PAGE_COPY_BREAK (test build only) removes one check of the copy.
"""
import json
import os
import subprocess
import sys
import threading
import time
import traceback

WINDOWS = os.name == "nt"
ROOT = None
DRV = None          # module firebird.driver after init()
DB_USER = "SYSDBA"


def init(root):
    """Point the process to the Firebird root (embedded access) and import the driver."""
    global ROOT, DRV
    ROOT = os.path.abspath(root)
    os.environ["FIREBIRD"] = ROOT
    if WINDOWS:
        os.environ["PATH"] = ROOT + os.pathsep + os.environ["PATH"]
        lib = os.path.join(ROOT, "fbclient.dll")
    else:
        os.environ["LD_LIBRARY_PATH"] = os.path.join(ROOT, "lib") + os.pathsep + os.environ.get("LD_LIBRARY_PATH", "")
        lib = os.path.join(ROOT, "lib", "libfbclient.so")
    import firebird.driver as drv
    drv.driver_config.fb_client_library.value = lib
    DRV = drv
    return drv


def tool(name):
    if WINDOWS:
        return os.path.join(ROOT, name + ".exe")
    return os.path.join(ROOT, "bin", name)


def page_copy_on():
    return os.environ.get("FB_PAGE_COPY", "") != "0"


def build_tag():
    return "on" if page_copy_on() else "off"


def create_db(path, page_size=8192):
    if os.path.exists(path):
        os.remove(path)
    subprocess.run([tool("isql"), "-q", "-user", DB_USER], text=True, check=True, stdout=subprocess.DEVNULL,
                   input="create database '%s' page_size %d default character set utf8;\n" % (path, page_size))
    # forced writes off: with forced writes a sweep after heavy updates writes the pages one by one to disk
    # (seen on Linux: 36 GB of writes in 40 minutes for a database of 500 MB); the copy does not depend on it
    subprocess.run([tool("gfix"), "-write", "async", "-user", DB_USER, path], check=True,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def connect(db):
    return DRV.connect(db, user=DB_USER, charset="UTF8")


def tpb(code, lock_timeout=-1):
    """Transaction parameters by the code of the plan: SN, RCC, RCV, RCN; lock_timeout -1 = WAIT, 0 = NO WAIT."""
    iso = {
        "SN": DRV.Isolation.SNAPSHOT,
        "RCC": DRV.Isolation.READ_COMMITTED_READ_CONSISTENCY,
        "RCV": DRV.Isolation.READ_COMMITTED_RECORD_VERSION,
        "RCN": DRV.Isolation.READ_COMMITTED_NO_RECORD_VERSION,
    }[code]
    return DRV.tpb(iso, lock_timeout=lock_timeout)


def snapshot_tpb(number):
    return DRV.TPB(isolation=DRV.Isolation.SNAPSHOT, at_snapshot_number=number).get_buffer()


STATS_KEYS = ("copies", "taken", "nottaken", "lostown", "lostcommit", "offstarts", "offcalls")


def page_copy_stats(cur):
    """Counters of the test build (process-wide), or None for a build without them."""
    try:
        cur.execute("select rdb$get_context('SYSTEM', 'PAGE_COPY_STATS') from rdb$database")
        value = cur.fetchone()[0]
    except Exception:            # noqa: BLE001 - a vanilla build has no such variable
        return None
    if not value:
        return None
    return {k: int(v) for k, v in (item.split("=") for item in value.split())}


def stats_delta(after, before):
    if after is None or before is None:
        return None
    return {k: after[k] - before[k] for k in STATS_KEYS}


STOP_AT = [0.0]


def stop_time(seconds):
    STOP_AT[0] = time.time() + seconds
    return STOP_AT[0]


class Report:
    """Thread-safe counters and violations of one test run."""

    def __init__(self, test, args):
        self.test = test
        self.args = args
        self.lock = threading.Lock()
        self.counts = {}
        self.violations = []
        self.errors = {}
        self.exact = []         # lines that must be equal with the copy off and on (oracle O5)
        self.info = {}
        self.started = time.time()
        self.log_size = self._log_size()

    @staticmethod
    def _log_size():
        path = os.path.join(ROOT, "firebird.log")
        return os.path.getsize(path) if os.path.exists(path) else 0

    def count(self, key, n=1):
        with self.lock:
            self.counts[key] = self.counts.get(key, 0) + n

    def violation(self, what, detail):
        with self.lock:
            if len(self.violations) < 50:
                self.violations.append({"what": what, "detail": str(detail)[:400],
                                        "t": round(time.time() - self.started, 1)})
            self.counts["violations"] = self.counts.get("violations", 0) + 1

    def error(self, where, exc):
        """An expected engine error (update conflict, deadlock, lock time-out): counted by its kind."""
        text = str(exc).splitlines()[0] if str(exc) else type(exc).__name__
        key = "%s: %s" % (where, text[:80])
        with self.lock:
            self.errors[key] = self.errors.get(key, 0) + 1

    def firebird_log_new(self):
        path = os.path.join(ROOT, "firebird.log")
        if not os.path.exists(path):
            return []
        with open(path, "rb") as f:
            f.seek(self.log_size)
            text = f.read().decode("utf-8", "replace")
        bad = ("bugcheck", "internal", "corrupt", "wrong page type", "assert", "access violation")
        return [line.strip() for line in text.splitlines() if any(b in line.lower() for b in bad)]

    def finish(self, db=None, require=None, extra_ok=True):
        """Check the database (O6) and print RESULT. require: dict of count keys that must be > 0."""
        ok = extra_ok and not self.violations
        if db:
            rc, out = check_db(db)
            self.info["gfix"] = {"rc": rc, "out": out[:300]}
            ok = ok and rc == 0 and not out.strip()
        new_log = self.firebird_log_new()
        self.info["firebird_log"] = new_log[:10]
        ok = ok and not new_log
        missing = [k for k in (require or {}) if self.counts.get(k, 0) <= 0]
        if missing:
            self.info["missing"] = missing
            ok = False
        result = {
            "test": self.test, "copy": build_tag(), "break": os.environ.get("FB_PAGE_COPY_BREAK", ""),
            "root": ROOT, "ok": ok, "seconds": round(time.time() - self.started, 1),
            "args": self.args, "counts": self.counts, "errors": self.errors,
            "violations": self.violations, "exact": self.exact, "info": self.info,
        }
        print("RESULT " + json.dumps(result, ensure_ascii=False, default=str))
        sys.stdout.flush()
        os._exit(0 if ok else 1)


def check_db(db):
    """gfix -v -full: return code and the output (empty output = no errors)."""
    r = subprocess.run([tool("gfix"), "-v", "-full", "-user", DB_USER, db], capture_output=True, text=True)
    return r.returncode, (r.stdout + r.stderr).strip()


def run_threads(targets):
    """Start the threads (target, args), wait for all; an unexpected exception is a violation of the report."""
    threads = [threading.Thread(target=t, args=a, daemon=True) for t, a in targets]
    for th in threads:
        th.start()
    for th in threads:
        th.join()


def guarded(report, name):
    """Decorator: an unexpected Python exception in a worker becomes a violation, not a silent thread death."""
    def wrap(fn):
        def inner(*a, **kw):
            try:
                return fn(*a, **kw)
            except Exception as exc:     # noqa: BLE001
                report.violation("worker crash " + name, traceback.format_exc()[-400:] + repr(exc))
        return inner
    return wrap


def is_expected_error(exc):
    """Engine errors that a concurrent workload may raise: conflicts, deadlocks, lock time-outs."""
    text = str(exc).lower()
    return any(s in text for s in ("deadlock", "update conflict", "lock conflict", "lock time-out",
                                   "concurrent transaction", "record not found for user", "no wait"))


def parse_args(argv, defaults):
    """argv: <root> <db file> [key=value ...]; defaults: dict of the test options (types from the defaults)."""
    if len(argv) < 3:
        raise SystemExit(__doc__)
    opts = dict(defaults)
    for item in argv[3:]:
        k, v = item.split("=", 1)
        if k not in opts:
            raise SystemExit("unknown option %s, known: %s" % (k, ", ".join(opts)))
        d = defaults[k]
        opts[k] = type(d)(v) if not isinstance(d, (list, tuple)) else v.split(",")
    return argv[1], argv[2], opts


# ---------------------------------------------------------------- services in this process
# Embedded Super holds the database file while it is open: gfix and gstat of another process cannot open it.
# The service manager of this process can.

def services():
    return DRV.connect_server("service_mgr", user=DB_USER)


def sweep(db, workers=None):
    with services() as srv:
        srv.database.sweep(database=db, parallel_workers=workers)


def record_versions(db, tables):
    """Total back versions of the tables (gstat -r): {table: versions}."""
    lines = []
    with services() as srv:
        srv.database.get_statistics(database=db, flags=DRV.SrvStatFlag.RECORD_VERSIONS,
                                    tables=[t.upper() for t in tables], callback=lines.append)
    result, table = {}, None
    for line in lines:
        s = line.strip()
        if s and "(" in s and ")" in s and s.split(" (")[0].upper() in [t.upper() for t in tables]:
            table = s.split(" (")[0].upper()
        if table and "total versions:" in s:
            result[table] = int(s.split("total versions:")[1].split(",")[0])
            table = None
    return result


# ---------------------------------------------------------------- sentinel: a stale copy detector for any test
class Sentinel:
    """Table SENT_X: 12 neighbouring keys on one data page; a toucher adds 1000 to V of all 12 records in one
    transaction every `period` seconds (a page with back versions is not copied: between the touches the garbage
    collection cleans the page and the readers copy it again). check(c, iso) reads the 12 records with an
    explicit PSQL cursor (no copy) and then with a prepared statement that keeps its copy: in SNAPSHOT both
    must be equal, in READ COMMITTED the later read can not show fewer touches. A stale copy fails this.
    Use: s = Sentinel(con, report) after the database is made; s.toucher as a thread target;
    s.check(connection, iso) from the readers (it keeps its own cursors per connection)."""

    Q = "select count(*), sum(v) from sent_x where id between ? and ? plan (sent_x index (sent_x_pk))"
    REF = """execute block (a integer = ?, b integer = ?) returns (c integer, s bigint) as
      declare x bigint; declare cr cursor for (select v from sent_x where id between :a and :b);
    begin c = 0; s = 0; open cr;
      while (1 = 1) do begin fetch cr into :x; if (row_count = 0) then leave; c = c + 1; s = s + x; end
      close cr; suspend; end"""

    def __init__(self, con, report, db, period=3.0, create=True):
        self.rep, self.db, self.period = report, db, period
        k = con.cursor()
        if create:
            k.execute("create table sent_x (id integer not null, v bigint, pad varchar(300), "
                      "constraint sent_x_pk primary key (id))")
            con.commit()
            k.execute("""execute block as declare i integer = 0; begin
                while (i < 2000) do begin
                  insert into sent_x values (:i, :i, lpad('', 250, uuid_to_char(gen_uuid()))); i = i + 1; end end""")
            con.commit()
        k.execute("select id, rdb$db_key from sent_x where id between 500 and 800 order by id")
        run = []
        for key, dbk in k.fetchall():
            recno = int.from_bytes(dbk[4:8], "little")
            if run and (key != run[-1][0] + 1 or recno != run[-1][1] + 1):
                run = []
            run.append((key, recno))
            if len(run) == 14:
                break
        con.commit()
        self.lo, self.hi = run[1][0], run[12][0]
        self.base = sum(range(self.lo, self.hi + 1))
        self.cursors = {}

    def toucher(self):
        c = connect(self.db)
        c.main_transaction.default_tpb = tpb("RCC")
        k = c.cursor()
        while time.time() < STOP_AT[0]:
            time.sleep(self.period)
            try:
                k.execute("update sent_x set v = v + 1000 where id between ? and ?", (self.lo, self.hi))
                c.commit()
                self.rep.count("sentinel_touches")
            except Exception as exc:     # noqa: BLE001
                self.rep.error("sentinel toucher", exc)
                c.rollback()
        c.close()

    def check(self, c, iso):
        ks = self.cursors.get(id(c))
        if ks is None:
            ks = self.cursors[id(c)] = (c.cursor(), c.cursor())
        kref, kq = ks
        kref.execute(self.REF, (self.lo, self.hi))
        ref = tuple(kref.fetchone())
        kq.execute(self.Q, (self.lo, self.hi))
        row = tuple(kq.fetchone())
        n_ref, r1 = divmod(int(ref[1]) - self.base, 12000)
        n_copy, r2 = divmod(int(row[1]) - self.base, 12000)
        if ref[0] != 12 or row[0] != 12 or r1 or r2:
            self.rep.violation("sentinel O1", (iso, ref, row))
        elif (iso == "SN" and n_copy != n_ref) or n_copy < n_ref:
            self.rep.violation("sentinel stale copy", (iso, n_ref, n_copy))
        self.rep.count("sentinel_checks")
