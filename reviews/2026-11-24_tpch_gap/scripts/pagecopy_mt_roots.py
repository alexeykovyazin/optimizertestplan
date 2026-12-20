"""pagecopy_mt_roots.py <source root> <engine file> <destination folder> - make the Firebird roots of the
multi-threaded page copy tests (PAGE-COPY-MT-TEST-PLAN-2026-12-20.md):
  ss  - ServerMode = Super,   ReadConsistency = 1 (default)
  cl  - ServerMode = Classic, ReadConsistency = 1
  ss0 - ServerMode = Super,   ReadConsistency = 0
  cl0 - ServerMode = Classic, ReadConsistency = 0
  sc, sc0 - SuperClassic; ss_bg, ss_coop - GCPolicy background / cooperative; ss_par - ParallelWorkers = 4
The engine file (engine13.dll or libEngine13.so) of the source root is replaced by the given one.
Temporary files go to <destination folder>/tmp. Works on Windows and Linux (embedded use)."""
import os
import shutil
import sys

src, engine, dest = sys.argv[1], sys.argv[2], sys.argv[3]
ROOTS = {
    "ss": ("Super", 1),
    "cl": ("Classic", 1),
    "ss0": ("Super", 0),
    "cl0": ("Classic", 0),
    "sc": ("SuperClassic", 1),
    "sc0": ("SuperClassic", 0),
    "ss_bg": ("Super", 1, "GCPolicy = background"),
    "ss_coop": ("Super", 1, "GCPolicy = cooperative"),
    "ss_par": ("Super", 1, "ParallelWorkers = 4", "MaxParallelWorkers = 8"),
}
tmp = os.path.join(dest, "tmp")
os.makedirs(tmp, exist_ok=True)
for name, (mode, rc, *extra) in ROOTS.items():
    root = os.path.join(dest, "roots", name)
    if os.path.exists(root):
        shutil.rmtree(root)
    shutil.copytree(src, root, ignore=shutil.ignore_patterns("firebird.log", "*.fdb.tmp"))
    plugins = os.path.join(root, "plugins")
    shutil.copy2(engine, os.path.join(plugins, os.path.basename(engine)))
    conf = os.path.join(root, "firebird.conf")
    with open(conf, "w", newline="\n") as f:
        f.write("# page copy multi-threaded tests, root %s\n" % name)
        f.write("ServerMode = %s\n" % mode)
        f.write("ReadConsistency = %d\n" % rc)
        f.write("TempDirectories = %s\n" % tmp)
        f.write("BugcheckAbort = 0\n")
        for line in extra:
            f.write(line + "\n")
    print("root", root, mode, "ReadConsistency", rc)
