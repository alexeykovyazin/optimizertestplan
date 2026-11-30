"""cpu_probe.py <label> - the speed of one CPU core right now: the time of a fixed loop of integer additions.
It does not touch Firebird and the disk; a longer time means the processor runs at a lower frequency."""
import sys
import time

best = None
for _ in range(3):
    t = time.perf_counter()
    s = 0
    for i in range(12_000_000):
        s += i
    d = time.perf_counter() - t
    best = d if best is None or d < best else best
print("cpu probe %s: %.3f s" % (sys.argv[1] if len(sys.argv) > 1 else "", best), flush=True)
