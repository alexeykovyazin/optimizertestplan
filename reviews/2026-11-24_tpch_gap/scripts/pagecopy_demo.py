"""pagecopy_demo.py <firebird root> <database file> [runs] - a small demonstration of the data page copy
(branch feature/singlepage of HQbird, PR IBSurgeon/hqbird#132).

Creates a database with two tables (pagecopy_demo_setup.sql), then runs pagecopy_demo.sql by isql in
embedded mode with FB_PAGE_COPY=0 (old way: one page fetch per record) and without it (page copy).
The queries have no PLAN clause. Prints for every query the plan, the page fetches and the best time
of [runs] runs (default 3) in both modes. The results of the queries must be equal in both modes."""
import os
import re
import subprocess
import sys

root, dbfile = sys.argv[1], sys.argv[2]
runs = int(sys.argv[3]) if len(sys.argv) > 3 else 3
here = os.path.dirname(os.path.abspath(__file__))
isql = os.path.join(root, "isql.exe" if os.name == "nt" else "bin/isql")
gfix = os.path.join(root, "gfix.exe" if os.name == "nt" else "bin/gfix")
env = dict(os.environ, FIREBIRD=root)

if not os.path.exists(dbfile):
    subprocess.run([isql, "-q", "-user", "SYSDBA"], text=True, check=True, env=env,
                   input="create database '%s' page_size 8192;\n" % dbfile)
    subprocess.run([isql, "-q", "-user", "SYSDBA", dbfile, "-i", os.path.join(here, "pagecopy_demo_setup.sql")],
                   check=True, env=env)
    # the tables must fit into the page cache: the demonstration measures the engine, not the disk
    subprocess.run([gfix, "-user", "SYSDBA", "-buffers", "40000", dbfile], check=True, env=env)


def run(copy_off):
    e = dict(env)
    e.pop("FB_PAGE_COPY", None)
    if copy_off:
        e["FB_PAGE_COPY"] = "0"
    out = subprocess.run([isql, "-q", "-user", "SYSDBA", dbfile, "-i", os.path.join(here, "pagecopy_demo.sql")],
                         capture_output=True, text=True, env=e).stdout
    res, plan, label = {}, [], None
    for line in out.splitlines():
        s = line.strip()
        if s.startswith("PLAN"):
            plan.append(s)
        elif re.match(r"^Q\s+q\d+$", s):
            label = s.split()[-1]
            res[label] = {"plan": " ".join(plan), "result": []}
            plan = []
        elif label and re.match(r"^(COUNT|SUM)\s", s):
            res[label]["result"].append(s.split()[-1])
        elif label and s.startswith("Elapsed time"):
            res[label]["time"] = float(s.split("=")[1].split()[0])
        elif label and s.startswith("Fetches"):
            res[label]["fetches"] = int(s.split("=")[1])
    return res


best = {}
for i in range(runs):
    for copy_off in (True, False):
        for q, r in run(copy_off).items():
            b = best.setdefault((q, copy_off), r)
            b["time"] = min(b["time"], r["time"])

print("| query | fetches, old way | fetches, page copy | time, old way, s | time, page copy, s | change | same result |")
print("|---|---|---|---|---|---|---|")
for q in sorted(set(k[0] for k in best), key=lambda x: int(x[1:])):
    a, b = best[(q, True)], best[(q, False)]
    print("| %s | %d | %d | %.3f | %.3f | %+.0f %% | %s |" % (
        q, a["fetches"], b["fetches"], a["time"], b["time"], 100 * (b["time"] - a["time"]) / a["time"],
        "yes" if a["result"] == b["result"] and a["plan"] == b["plan"] else "NO"))
print()
for q in sorted(set(k[0] for k in best), key=lambda x: int(x[1:])):
    print(q, best[(q, False)]["plan"])
