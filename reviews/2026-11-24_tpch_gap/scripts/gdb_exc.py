# gdb -batch -x gdb_exc.py <python> <core>: find the C++ exception in flight on the current thread stack,
# print its Firebird status vector (codes and string arguments)
import gdb
inf = gdb.selected_inferior()
sp = int(gdb.parse_and_eval("$sp"))
MAGIC = 0x474e5543432b2b00
def u64(a):
    return int.from_bytes(bytes(inf.read_memory(a, 8)), "little")
seen = set()
for off in range(0, 256 * 1024, 8):
    try:
        p = u64(sp + off)
        if p in seen or p < 0x10000:
            continue
        if u64(p) != MAGIC:
            continue
    except gdb.MemoryError:
        continue
    seen.add(p)
    obj = p + 32
    try:
        sv = u64(obj + 8)
        out = []
        i = 0
        while i < 20:
            t = u64(sv + 8 * i)
            if t == 0:
                break
            v = u64(sv + 8 * (i + 1))
            if t == 2 or t == 5:
                s = gdb.selected_inferior().read_memory(v, 120).tobytes().split(b"\0")[0].decode(errors="replace")
                out.append("str:" + s)
            else:
                out.append("%d:%d" % (t, v))
            i += 2
        print("EXC at", hex(p), "vtable", hex(u64(obj)), " ".join(out))
    except gdb.MemoryError as e:
        print("EXC at", hex(p), "unreadable", e)
