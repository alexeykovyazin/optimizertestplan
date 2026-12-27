"""b27.py - common part of the 2027R2Beta stand runs: arms, private servers, query lists."""
import os, shutil, socket, subprocess, sys, time, warnings
warnings.filterwarnings("ignore")
sys.path.insert(0, r"E:\bench\harness")
import fbenv
BASE = r"<STAND>"
ARMS = {"P5": ("p129", "p129_old.conf", 3458), "B5": ("beta", "beta_old.conf", 3457), "B9": ("beta", "beta_all.conf", 3457)}
SUITES = [("tpch", "tpch", r"E:\bench\queries_hu"), ("jcch-norm", "jcch", r"E:\bench\queries_hu"),
          ("jcch-skew", "jcch", r"E:\bench\queries_hu"), ("dsb-s1", "dsb", r"E:\bench\queries_hu"),
          ("dsb-s2", "dsb", r"E:\bench\queries_hu"), ("job", "imdb", r"E:\bench\queries"),
          ("job-light", "imdb", r"E:\bench\queries"), ("job-complex", "imdb", r"E:\bench\queries"),
          ("ceb-imdb-regen", "imdb", r"E:\bench\queries"), ("scale", "imdb", r"E:\bench\queries"),
          ("synthetic", "imdb", r"E:\bench\queries"), ("stats-ceb", "stats", r"E:\bench\queries"),
          ("stats-ceb-single", "stats", r"E:\bench\queries"), ("stats-ceb-subplans", "stats", r"E:\bench\queries"), ("sqlstorm", "ss", None)]
DB = {s: d for s, d, _ in SUITES}
def qdir(suite):
    root = {s: r for s, _, r in SUITES}[suite]
    return r"E:\sqlstorm\ab6\qall" if root is None else os.path.join(root, suite)
def sql_of(suite, q):
    return open(os.path.join(qdir(suite), q + ".sql"), encoding="utf-8").read().strip().rstrip(";")
def names(suite):
    n = [f[:-4] for f in os.listdir(qdir(suite)) if f.endswith(".sql")]
    return sorted(n, key=lambda x: int(x)) if suite == "sqlstorm" else sorted(n)
class Server:
    def __init__(self, arm):
        self.arm = arm; d, conf, self.port = ARMS[arm]; self.root = os.path.join(BASE, d)
        shutil.copy(os.path.join(BASE, conf), os.path.join(self.root, "firebird.conf")); self.proc = None
    def start(self):
        self.proc = subprocess.Popen([os.path.join(self.root, "firebird.exe"), "-a"], cwd=self.root)
        for _ in range(60):
            time.sleep(0.5)
            if self.proc.poll() is not None: raise RuntimeError("server %s ended, code %s" % (self.arm, self.proc.returncode))
            try:
                socket.create_connection(("127.0.0.1", self.port), 1).close(); return self
            except OSError: pass
        raise RuntimeError("no answer on port %d" % self.port)
    def alive(self): return self.proc is not None and self.proc.poll() is None
    def stop(self):
        if self.alive(): self.proc.terminate(); self.proc.wait(30)
    def connect(self, db):
        fbenv.ensure_client()
        from firebird.driver import connect
        c = connect("inet://localhost:%d/%s" % (self.port, db), user=fbenv.FB_USER, password=fbenv.FB_PASSWORD, charset="UTF8")
        return c
