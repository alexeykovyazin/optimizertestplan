"""pagecopy_mt_run.py <test script> <root> <db file> <out jsonl> [variants] [key=value ...]
Run one multi-threaded page copy test with the copy off and on (oracle O5: the "exact" lines must be equal)
and append the RESULT lines to <out jsonl>. variants: comma list of off, on, break:<letters> (default off,on).
A run that does not finish in (seconds option or 60) * 3 + 600 s is killed and counted as a hang.
Exit code 0 when every run passed, the exact lines are equal and every break run failed."""
import json
import os
import subprocess
import sys
import time

script, root, db, out = sys.argv[1:5]
rest = sys.argv[5:]
variants = ["off", "on"]
if rest and "=" not in rest[0]:
    variants = rest[0].split(",")
    rest = rest[1:]
seconds = 60.0
for item in rest:
    if item.startswith("seconds="):
        seconds = float(item.split("=", 1)[1])
limit = seconds * 3 + 600

results = {}
for v in variants:
    env = dict(os.environ, FIREBIRD=os.path.abspath(root))
    if os.name != "nt":                  # gfix of the root needs its libraries
        env["LD_LIBRARY_PATH"] = os.path.join(os.path.abspath(root), "lib")
    env.pop("FB_PAGE_COPY", None)
    env.pop("FB_PAGE_COPY_BREAK", None)
    if v == "off":
        env["FB_PAGE_COPY"] = "0"
    elif v.startswith("break:"):
        env["FB_PAGE_COPY_BREAK"] = v.split(":", 1)[1]
    t0 = time.time()
    try:
        p = subprocess.run([sys.executable, "-u", script, root, db] + rest, env=env, capture_output=True,
                           text=True, timeout=limit)
        rc, text, err = p.returncode, p.stdout, p.stderr
    except subprocess.TimeoutExpired as exc:
        rc, text, err = -9, (exc.stdout or b"").decode() if isinstance(exc.stdout, bytes) else (exc.stdout or ""), "HANG"
    line = [x[x.index("RESULT {") + 7:] for x in text.splitlines() if "RESULT {" in x]
    if line:
        res = json.loads(line[-1])
    else:
        res = {"test": os.path.basename(script), "ok": False, "copy": v, "crash": True,
               "rc": rc, "stdout": text[-2000:], "stderr": err[-2000:]}
    if not res.get("crash") and os.path.exists(db):
        g = subprocess.run([os.path.join(root, "gfix.exe" if os.name == "nt" else "bin/gfix"), "-v", "-full",
                            "-user", "SYSDBA", db], capture_output=True, text=True, env=env)
        gout = (g.stdout + g.stderr).strip()
        res.setdefault("info", {})["gfix"] = {"rc": g.returncode, "out": gout[:300]}
        # warnings (for example orphan back versions after a dropped connection) are reported, errors fail
        gerr = [x for x in gout.splitlines() if x.strip() and "warnings" not in x
                and "Summary of validation errors" not in x]
        if g.returncode != 0 or gerr:
            res["ok"] = False
    res["variant"] = v
    res["wall"] = round(time.time() - t0, 1)
    results[v] = res
    with open(out, "a", encoding="utf-8") as f:
        f.write(json.dumps(res, ensure_ascii=False) + "\n")
    print("%-28s %-10s ok=%-5s %6.1fs violations=%d counts=%s" %
          (os.path.basename(script), v, res.get("ok"), res["wall"], len(res.get("violations", [])),
           json.dumps(res.get("counts", {}))[:300]))
    if res.get("violations"):
        print("   first violations:", json.dumps(res["violations"][:3], ensure_ascii=False)[:800])
    if res.get("crash"):
        print("   CRASH rc=%s stderr=%s" % (rc, err[-800:]))
    if res.get("info", {}).get("missing") or res.get("info", {}).get("firebird_log") or \
            res.get("info", {}).get("gfix", {}).get("out"):
        print("   info:", json.dumps(res.get("info"), ensure_ascii=False)[:800])

ok = True
for v, res in results.items():
    if v.startswith("break:"):
        # caught: the run failed, or its exact lines differ from the run with the copy off
        if res.get("ok") and "off" in results and res.get("exact") and \
                res.get("exact") != results["off"].get("exact"):
            print("BREAK %s caught by the exact lines (oracle O5)" % v)
        elif res.get("ok"):
            print("BREAK %s NOT CAUGHT: the test passed on a broken engine" % v)
            ok = False
    elif not res.get("ok"):
        ok = False
if "off" in results and "on" in results:
    a, b = results["off"].get("exact", []), results["on"].get("exact", [])
    if a != b:
        ok = False
        diff = [(i, x, y) for i, (x, y) in enumerate(zip(a, b)) if x != y][:5]
        print("EXACT DIFFERS: %d vs %d lines, first %s" % (len(a), len(b), diff))
print("SUMMARY", os.path.basename(script), "PASS" if ok else "FAIL")
sys.exit(0 if ok else 1)
