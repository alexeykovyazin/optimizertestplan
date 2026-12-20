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
    cur.execute("select rdb$get_context('SYSTEM', 'PAGE_COPY_STATS') from rdb$database")
    value = cur.fetchone()[0]
    if not value:
        return None
    return {k: int(v) for k, v in (item.split("=") for item in value.split())}


def stats_delta(after, before):
    if after is None or before is None:
        return None
    return {k: after[k] - before[k] for k in STATS_KEYS}


def stop_time(seconds):
    return time.time() + seconds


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
