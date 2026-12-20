"""pagecopy_mt_shard.py <shard> <roots folder> <out folder> [scale=1.0] - run one shard (batch) of the
multi-threaded page copy tests on one machine (PAGE-COPY-MT-TEST-PLAN-2026-12-20.md, section 3.3).

<roots folder> holds the roots made by pagecopy_mt_roots.py (ss, cl, ss0, ...); databases go to
<out folder>/db, results to <out folder>/<shard>.jsonl and <shard>.log; <out folder>/progress.txt gets one line
per job, <out folder>/DONE is made at the end. scale multiplies durations, rounds and cycles (0.02 = smoke).
Shards: SS-A SS-B SS-C (Super), CS-A CS-B CS-C (Classic), SC (SuperClassic), or a list "MT-01:ss,MT-04:cl"."""
import os
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
shard, roots, out = sys.argv[1], sys.argv[2], sys.argv[3]
scale = 1.0
for a in sys.argv[4:]:
    if a.startswith("scale="):
        scale = float(a[6:])
LONG, BREAK = 900, 120               # seconds of the off/on runs and of the break runs (scale 1)

TESTS = {
    "MT-01": ("pagecopy_mt_01_transfer.py", "st", {}),
    "MT-02": ("pagecopy_mt_02_latest.py", "c", {}),
    "MT-03": ("pagecopy_mt_03_shared_snapshot.py", "t", {}),
    "MT-04": ("pagecopy_mt_04_page_reuse.py", "st", {}),
    "MT-05": ("pagecopy_mt_05_fragments.py", "st", {}),
    "MT-06": ("pagecopy_mt_06_gc.py", "st", {}),
    "MT-07": ("pagecopy_mt_06_gc.py", "", {}),
    "MT-08": ("pagecopy_mt_06_gc.py", "", {"sweep": 60}),
    "MT-09": ("pagecopy_mt_06_gc.py", "", {"backout": 1}),
    "MT-10": ("pagecopy_mt_10_limbo.py", "", {"cycles": 20}),
    "MT-11": ("pagecopy_mt_11_own_writes.py", "o", {"rounds": 300}),
    "MT-12": ("pagecopy_mt_12_restart.py", "", {}),
    "MT-13": ("pagecopy_mt_13_recursive.py", "st", {}),
    "MT-14": ("pagecopy_mt_14_gtt.py", "", {}),
    "MT-15": ("pagecopy_mt_15_cancel.py", "st", {}),
}
# rc0 roots: MT-02 needs ReadConsistency = 0 (else RCV and RCN become READ CONSISTENCY)
SHARDS = {
    "SS-A": "MT-01:ss MT-02:ss0 MT-04:ss MT-05:ss",
    "SS-B": "MT-06:ss MT-07:ss_bg MT-07:ss_coop MT-08:ss_par MT-09:ss MT-10:ss",
    "SS-C": "MT-11:ss MT-12:ss MT-13:ss MT-14:ss MT-15:ss",
    "CS-A": "MT-01:cl MT-02:cl0 MT-03:cl MT-04:cl MT-05:cl",
    "CS-B": "MT-06:cl MT-08:cl MT-09:cl MT-10:cl",
    "CS-C": "MT-11:cl MT-12:cl MT-13:cl MT-14:cl MT-15:cl",
    "SC": "MT-01:sc MT-02:sc0 MT-04:sc MT-05:sc MT-06:sc MT-09:sc MT-10:sc MT-11:sc MT-12:sc MT-13:sc MT-14:sc "
          "MT-15:sc",
}
spec = SHARDS.get(shard, shard.replace(",", " "))
jobs = [item.split(":") for item in spec.split()]
os.makedirs(os.path.join(out, "db"), exist_ok=True)
name = shard if shard in SHARDS else "custom"
jsonl = os.path.join(out, name + ".jsonl")
log = open(os.path.join(out, name + ".log"), "a", encoding="utf-8")
progress = open(os.path.join(out, "progress.txt"), "a", encoding="utf-8")


def note(text):
    line = "%s %s" % (time.strftime("%Y-%m-%d %H:%M:%S"), text)
    progress.write(line + "\n")
    progress.flush()
    print(line, flush=True)


long_s = LONG * scale * (0.33 if shard == "SC" else 1.0)
failed = 0
for n, (test, root) in enumerate(jobs, 1):
    script, breaks, args = TESTS[test]
    extra = ["%s=%s" % (k, max(1, int(v * scale)) if k in ("rounds", "cycles", "sweep") else v) for k, v in args.items()]
    if test == "MT-12" and root.startswith("cl"):
        extra.append("threads=4")    # Classic: lock waits make 8 threads very slow
    runs = [("off,on", ["seconds=%d" % max(20, long_s)])]
    if breaks and shard != "SC":
        runs.append((",".join("break:" + b for b in breaks), ["seconds=%d" % max(20, BREAK * scale)]))
    for variants, secs in runs:
        db = os.path.join(out, "db", "%s_%s.fdb" % (test.replace("-", ""), root))
        cmd = [sys.executable, "-u", os.path.join(HERE, "pagecopy_mt_run.py"), os.path.join(HERE, script),
               os.path.join(roots, root), db, jsonl, variants] + secs + extra
        note("job %d/%d %s %s %s START" % (n, len(jobs), test, root, variants))
        log.write("\n### %s %s %s\n" % (test, root, " ".join(cmd[3:])))
        log.flush()
        p = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        log.write(p.stdout)
        log.flush()
        summary = [x for x in p.stdout.splitlines() if x.startswith(("SUMMARY", "BREAK", "EXACT"))]
        note("job %d/%d %s %s %s END rc=%d %s" % (n, len(jobs), test, root, variants, p.returncode,
                                                  " | ".join(summary)[:300]))
        failed += p.returncode != 0
        for f in os.listdir(os.path.join(out, "db")):
            os.remove(os.path.join(out, "db", f))
note("SHARD %s END failed_jobs=%d" % (name, failed))
open(os.path.join(out, "DONE"), "w").write("failed_jobs=%d\n" % failed)
