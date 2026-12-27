"""fbtrace_stat.py - execution statistics of statements, collected with fbtracemgr.

The class starts the utility fbtracemgr (a user trace session) and reads its output.  The session logs
every finished statement of one database with print_perf = true.  Each record gives: server time in ms,
page reads, writes, fetches, marks, the number of fetched records and the record counters of every table
(Natural, Index and the other columns of the trace table).

    ts = TraceStat(r"C:\fb\fbtracemgr.exe", "localhost/3056:service_mgr", "E:/data/TPCH.FDB", workdir)
    ts.start()              # database: one name or a list of names; a name is an alias or a file
    ... run a statement in the attachment with the id att ...
    rec = ts.wait(att)      # dict: ms, reads, writes, fetches, marks, records, rec_seq, rec_idx, tstats
    ts.stop()

The user name and the password go to fbtracemgr in the environment (ISC_USER, ISC_PASSWORD), not in the
command line.  The trace output is read in a thread of its own.  A record is complete when the next
record starts or when no new line comes for one second.
"""
import os, re, subprocess, threading, time, collections

# The section name is a SIMILAR TO pattern, as in the example in fbtrace.conf.  The trace compares it with
# the name that the client gave at attach: an alias, or a path (pattern: any path, then the file name).
CONFIG = """database = (%s)
{
	enabled = true
	log_statement_finish = true
	print_perf = true
	print_plan = true
	explain_plan = true
	time_threshold = 0
	max_sql_length = 3000
	exclude_filter = %%(RDB$SET_CONTEXT|MON$)%%
}
"""
HEAD = re.compile(r"^\d{4}-\d\d-\d\dT[\d:.]+ \([0-9A-Fa-f:]+\) (.*)$")
ATT = re.compile(r"\(ATT_(\d+),")
PERF = re.compile(r"^\s*(\d+) ms(,|$)")
ITEMS = (("reads", r"(\d+) read\(s\)"), ("writes", r"(\d+) write\(s\)"),
         ("fetches", r"(\d+) fetch\(es\)"), ("marks", r"(\d+) mark\(s\)"))
KEYS = ("reads", "writes", "fetches", "marks", "rec_seq", "rec_idx")


def parse_record(lines):
    """lines of one trace record -> dict, or None when it is not a finished statement of an attachment"""
    m = HEAD.match(lines[0])
    if not m or "EXECUTE_STATEMENT_FINISH" not in m.group(1):
        return None
    a = ATT.search(lines[1]) if len(lines) > 1 else None
    if not a:
        return None
    rec = dict(att=int(a.group(1)), failed="FAILED" in m.group(1), ms=None, records=None, sql="", tables={},
               reads=0, writes=0, fetches=0, marks=0)
    i = next((n for n, l in enumerate(lines) if l.startswith("-----")), None)
    j = None
    for n, l in enumerate(lines):
        r = re.match(r"^(\d+) records fetched", l)
        if r:
            rec["records"] = int(r.group(1)); j = j or n
        if PERF.match(l):
            rec["ms"] = int(PERF.match(l).group(1)); j = j or n
            for k, rx in ITEMS:
                v = re.search(rx, l)
                if v:
                    rec[k] = int(v.group(1))
        if l.startswith("Table ") and "Natural" in l:
            # columns are right-aligned: a value belongs to the column whose name ends at the same place
            ends = [(c.end(), c.group(0)) for c in re.finditer(r"\S+", l)][1:]
            for row in lines[n + 2:]:
                if not row.strip():
                    break
                name = row[:ends[0][0] - len(ends[0][1])].split()[0] if row.split() else ""
                vals = {}
                for v in re.finditer(r"\d+", row[len(name):]):
                    pos = v.end() + len(name)
                    col = min(ends, key=lambda e: abs(e[0] - pos))[1]
                    vals[col] = int(v.group(0))
                rec["tables"][name] = vals
    if i is not None:
        rec["sql"] = " ".join(" ".join(lines[i + 1:j]).split())[:200]
    user = {n: v for n, v in rec["tables"].items() if not n.startswith(("RDB$", "MON$", "SEC$"))}
    rec["rec_seq"] = sum(v.get("Natural", 0) for v in user.values())
    rec["rec_idx"] = sum(v.get("Index", 0) for v in user.values())
    rec["tstats"] = ";".join("%s:seq=%d,idx=%d" % (n, v.get("Natural", 0), v.get("Index", 0))
                             for n, v in sorted(user.items()))
    return rec


def db_pattern(name):
    """alias -> the alias; file -> any path, then the file name (the pattern %[\\/]name of fbtrace.conf)"""
    esc = lambda x: re.sub(r"([\[\](){}|*+?^%\\-])", r"\\\1", x)
    if re.search(r"[\\/.]", name):
        return "%[\\\\/]" + esc(os.path.basename(name))
    return esc(name)


class TraceStat:
    def __init__(self, fbtracemgr, service, database, workdir, user="SYSDBA", password=None, name="stat", env=None):
        self.raw = None
        self.exe = fbtracemgr; self.service = service; self.name = name
        self.conf = os.path.join(workdir, "fbtrace_%s_%d.conf" % (name, os.getpid()))
        with open(self.conf, "w") as f:
            f.write(CONFIG % "|".join(db_pattern(n) for n in ([database] if isinstance(database, str) else database)))
        self.env = dict(env or os.environ, ISC_USER=user)
        if password:
            self.env["ISC_PASSWORD"] = password
        self.recs = collections.defaultdict(collections.deque)     # attachment id -> finished statements
        self.lock = threading.Lock(); self.block = []; self.last = 0.0
        self.proc = None; self.sid = None; self.error = None

    def _flush(self):
        if self.block:
            rec = parse_record(self.block)
            if rec:
                self.recs[rec["att"]].append(rec)
            self.block = []

    def start(self, timeout=20):
        self.proc = subprocess.Popen([self.exe, "-se", self.service, "-start", "-name", self.name, "-config", self.conf],
                                     stdout=subprocess.PIPE, stderr=subprocess.STDOUT, env=self.env,
                                     encoding="utf-8", errors="replace")
        started = threading.Event()

        def reader():
            for line in self.proc.stdout:
                if self.raw: self.raw.write(line)
                line = line.rstrip("\r\n")
                m = re.match(r"Trace session ID (\d+) started", line)
                if m:
                    self.sid = int(m.group(1)); started.set(); continue
                with self.lock:
                    if HEAD.match(line):
                        self._flush()
                    self.block.append(line); self.last = time.time()
            if self.sid is None:
                self.error = "fbtracemgr: " + " ".join(self.block)[:300]
            started.set()
        threading.Thread(target=reader, daemon=True, name="trace-reader").start()
        if not started.wait(timeout) or self.sid is None:
            raise RuntimeError(self.error or "fbtracemgr did not start a trace session")
        return self.sid

    def wait(self, att, timeout=20, skip=("RDB$SET_CONTEXT",)):
        """next finished statement of the attachment; None when the trace gave no record in time"""
        end = time.time() + timeout
        while True:
            with self.lock:
                if self.block and time.time() - self.last > 1.0:
                    self._flush()
                q = self.recs[att]
                while q:
                    rec = q.popleft()
                    if not any(x in rec["sql"].upper() for x in skip):
                        return rec
            if time.time() > end or self.proc.poll() is not None:
                return None
            time.sleep(0.1)

    def stop(self):
        """stops the session with fbtracemgr -stop; the reading process then ends by itself"""
        try:
            subprocess.run([self.exe, "-se", self.service, "-stop", "-id", str(self.sid)], env=self.env,
                           capture_output=True, timeout=20)
            self.proc.wait(10)
        except Exception:
            if self.proc.poll() is None:
                self.proc.terminate()
        try:
            os.remove(self.conf)
        except OSError:
            pass
