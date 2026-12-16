"""sstime.py <old root> <new root> <query dir> <list file> <out file>: runs every query of the list on both roots
(alias ss, embedded isql, one process a query), prints the time and a hash of the sorted rows."""
import hashlib, os, subprocess, sys, time
old, new, qdir, lst, outp = sys.argv[1:6]
def run(root, sql):
    script = 'set heading off;\n' + sql.rstrip().rstrip(';') + ';\n'
    t = time.time()
    try:
        p = subprocess.run([os.path.join(root, 'isql.exe'), '-q', '-user', 'SYSDBA', 'ssx'], input=script.encode('utf-8'),
                           stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=180, cwd=root)
    except subprocess.TimeoutExpired:
        return 180.0, 'TIMEOUT', 0
    e = time.time() - t
    rows = sorted(l.strip() for l in p.stdout.decode('latin-1').splitlines() if l.strip())
    fail = any('Statement failed' in r for r in rows)
    return e, ('FAILED ' if fail else '') + hashlib.md5('\n'.join(rows).encode()).hexdigest()[:10], len(rows)
with open(outp, 'w') as f:
    for q in open(lst).read().split():
        sql = open(os.path.join(qdir, q), encoding='utf-8', errors='replace').read()
        a = run(old, sql); b = run(new, sql); a2 = run(old, sql); b2 = run(new, sql)
        line = '%-10s old %7.2f %7.2f new %7.2f %7.2f rows %d %d %s' % (q, a[0], a2[0], b[0], b2[0], a[2], b[2],
               'same' if a[1] == b[1] else 'DIFF %s %s' % (a[1], b[1]))
        print(line, flush=True); f.write(line + '\n')
