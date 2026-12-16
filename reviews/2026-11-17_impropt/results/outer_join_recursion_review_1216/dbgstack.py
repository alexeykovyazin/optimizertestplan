"""dbgstack.py <cwd> <symbol path> <command line> - run a program under the debug API, print the stack of the
first access violation (with the symbols of the PDB files) and stop the program."""
import ctypes
import ctypes.wintypes as wt
import sys

k32 = ctypes.WinDLL('kernel32', use_last_error=True)
dbg = ctypes.WinDLL('dbghelp', use_last_error=True)

DEBUG_ONLY_THIS_PROCESS = 2
EXCEPTION_DEBUG_EVENT, CREATE_PROCESS_DEBUG_EVENT, EXIT_PROCESS_DEBUG_EVENT, LOAD_DLL_DEBUG_EVENT = 1, 3, 5, 6
DBG_CONTINUE, DBG_EXCEPTION_NOT_HANDLED = 0x10002, 0x80010001
CONTEXT_FULL = 0x10000B


class STARTUPINFO(ctypes.Structure):
    _fields_ = [('cb', wt.DWORD), ('r', wt.LPWSTR), ('d', wt.LPWSTR), ('t', wt.LPWSTR), ('x', wt.DWORD * 8),
                ('f', wt.DWORD), ('w', wt.WORD), ('c', wt.WORD), ('p', ctypes.c_void_p), ('i', wt.HANDLE),
                ('o', wt.HANDLE), ('e', wt.HANDLE)]


class PROCESS_INFORMATION(ctypes.Structure):
    _fields_ = [('hProcess', wt.HANDLE), ('hThread', wt.HANDLE), ('pid', wt.DWORD), ('tid', wt.DWORD)]


class EXCEPTION_RECORD(ctypes.Structure):
    _fields_ = [('code', wt.DWORD), ('flags', wt.DWORD), ('rec', ctypes.c_void_p), ('addr', ctypes.c_void_p),
                ('nparams', wt.DWORD), ('info', ctypes.c_uint64 * 15)]


class EXCEPTION_DEBUG_INFO(ctypes.Structure):
    _fields_ = [('rec', EXCEPTION_RECORD), ('first', wt.DWORD)]


class CREATE_PROCESS_INFO(ctypes.Structure):
    _fields_ = [('hFile', wt.HANDLE), ('hProcess', wt.HANDLE), ('hThread', wt.HANDLE), ('base', ctypes.c_void_p)]


class LOAD_DLL_INFO(ctypes.Structure):
    _fields_ = [('hFile', wt.HANDLE), ('base', ctypes.c_void_p)]


class U(ctypes.Union):
    _fields_ = [('exc', EXCEPTION_DEBUG_INFO), ('cp', CREATE_PROCESS_INFO), ('dll', LOAD_DLL_INFO),
                ('pad', ctypes.c_byte * 200)]


class DEBUG_EVENT(ctypes.Structure):
    _fields_ = [('code', wt.DWORD), ('pid', wt.DWORD), ('tid', wt.DWORD), ('u', U)]


class CONTEXT(ctypes.Structure):
    _pack_ = 16
    _fields_ = [('home', ctypes.c_uint64 * 6), ('ContextFlags', wt.DWORD), ('MxCsr', wt.DWORD),
                ('seg', wt.WORD * 6), ('EFlags', wt.DWORD), ('dr', ctypes.c_uint64 * 6),
                ('Rax', ctypes.c_uint64), ('Rcx', ctypes.c_uint64), ('Rdx', ctypes.c_uint64),
                ('Rbx', ctypes.c_uint64), ('Rsp', ctypes.c_uint64), ('Rbp', ctypes.c_uint64),
                ('Rsi', ctypes.c_uint64), ('Rdi', ctypes.c_uint64), ('r8', ctypes.c_uint64 * 8),
                ('Rip', ctypes.c_uint64), ('rest', ctypes.c_byte * 976)]


class ADDRESS64(ctypes.Structure):
    _fields_ = [('Offset', ctypes.c_uint64), ('Segment', wt.WORD), ('Mode', wt.DWORD)]


class STACKFRAME64(ctypes.Structure):
    _fields_ = [('AddrPC', ADDRESS64), ('AddrReturn', ADDRESS64), ('AddrFrame', ADDRESS64),
                ('AddrStack', ADDRESS64), ('AddrBStore', ADDRESS64), ('FuncTableEntry', ctypes.c_void_p),
                ('Params', ctypes.c_uint64 * 4), ('Far', wt.BOOL), ('Virtual', wt.BOOL),
                ('Reserved', ctypes.c_uint64 * 3), ('KdHelp', ctypes.c_byte * 136)]


class SYMBOL_INFO(ctypes.Structure):
    _fields_ = [('SizeOfStruct', wt.ULONG), ('TypeIndex', wt.ULONG), ('Reserved', ctypes.c_uint64 * 2),
                ('Index', wt.ULONG), ('Size', wt.ULONG), ('ModBase', ctypes.c_uint64), ('Flags', wt.ULONG),
                ('Value', ctypes.c_uint64), ('Address', ctypes.c_uint64), ('Register', wt.ULONG),
                ('Scope', wt.ULONG), ('Tag', wt.ULONG), ('NameLen', wt.ULONG), ('MaxNameLen', wt.ULONG),
                ('Name', ctypes.c_char * 512)]


class IMAGEHLP_LINE64(ctypes.Structure):
    _fields_ = [('SizeOfStruct', wt.DWORD), ('Key', ctypes.c_void_p), ('LineNumber', wt.DWORD),
                ('FileName', ctypes.c_char_p), ('Address', ctypes.c_uint64)]


k32.OpenThread.restype = wt.HANDLE
dbg.SymFromAddr.argtypes = [wt.HANDLE, ctypes.c_uint64, ctypes.POINTER(ctypes.c_uint64), ctypes.c_void_p]
dbg.SymGetLineFromAddr64.argtypes = [wt.HANDLE, ctypes.c_uint64, ctypes.POINTER(wt.DWORD), ctypes.c_void_p]
dbg.SymFunctionTableAccess64.restype = ctypes.c_void_p
dbg.SymFunctionTableAccess64.argtypes = [wt.HANDLE, ctypes.c_uint64]
dbg.SymGetModuleBase64.restype = ctypes.c_uint64
dbg.SymGetModuleBase64.argtypes = [wt.HANDLE, ctypes.c_uint64]
dbg.SymLoadModuleEx.restype = ctypes.c_uint64
dbg.SymLoadModuleEx.argtypes = [wt.HANDLE, wt.HANDLE, ctypes.c_char_p, ctypes.c_char_p, ctypes.c_uint64, wt.DWORD,
                                ctypes.c_void_p, wt.DWORD]
dbg.StackWalk64.argtypes = [wt.DWORD, wt.HANDLE, wt.HANDLE, ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p,
                            ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p]


def stack(hp, tid):
    ht = k32.OpenThread(0x1FFFFF, False, tid)
    ctx = CONTEXT()
    ctx.ContextFlags = CONTEXT_FULL
    if not k32.GetThreadContext(wt.HANDLE(ht), ctypes.byref(ctx)):
        print('GetThreadContext failed', ctypes.get_last_error())
        return
    f = STACKFRAME64()
    f.AddrPC.Offset, f.AddrPC.Mode = ctx.Rip, 3
    f.AddrFrame.Offset, f.AddrFrame.Mode = ctx.Rbp, 3
    f.AddrStack.Offset, f.AddrStack.Mode = ctx.Rsp, 3
    for n in range(60):
        if not dbg.StackWalk64(0x8664, wt.HANDLE(hp), wt.HANDLE(ht), ctypes.byref(f), ctypes.byref(ctx), None,
                               ctypes.cast(dbg.SymFunctionTableAccess64, ctypes.c_void_p),
                               ctypes.cast(dbg.SymGetModuleBase64, ctypes.c_void_p), None):
            break
        pc = f.AddrPC.Offset
        if not pc:
            break
        sym = SYMBOL_INFO()
        sym.SizeOfStruct, sym.MaxNameLen = 88, 500
        disp = ctypes.c_uint64()
        name = '?'
        if dbg.SymFromAddr(wt.HANDLE(hp), pc, ctypes.byref(disp), ctypes.byref(sym)):
            name = sym.Name.decode('latin-1')
        elif n == 0:
            print('SymFromAddr err', ctypes.get_last_error(), 'modbase %x' % dbg.SymGetModuleBase64(wt.HANDLE(hp), pc))
        line = IMAGEHLP_LINE64()
        line.SizeOfStruct = ctypes.sizeof(line)
        d2 = wt.DWORD()
        where = ''
        if dbg.SymGetLineFromAddr64(wt.HANDLE(hp), pc, ctypes.byref(d2), ctypes.byref(line)):
            where = ' %s:%d' % (line.FileName.decode('latin-1').split('\\')[-1], line.LineNumber)
        print('%2d %016x %s%s' % (n, pc, name, where))


def main():
    cwd, sympath, cmd = sys.argv[1], sys.argv[2], sys.argv[3]
    si, pi = STARTUPINFO(), PROCESS_INFORMATION()
    si.cb = ctypes.sizeof(si)
    if not k32.CreateProcessW(None, ctypes.create_unicode_buffer(cmd), None, None, True, DEBUG_ONLY_THIS_PROCESS,
                              None, cwd, ctypes.byref(si), ctypes.byref(pi)):
        raise ctypes.WinError(ctypes.get_last_error())
    dbg.SymSetOptions(0x00000002 | 0x00000010)   # UNDNAME, LOAD_LINES, DEFERRED_LOADS
    hp = None
    ev = DEBUG_EVENT()
    while True:
        if not k32.WaitForDebugEvent(ctypes.byref(ev), 120000):
            print('timeout')
            break
        status = DBG_CONTINUE
        if ev.code == CREATE_PROCESS_DEBUG_EVENT:
            hp = ev.u.cp.hProcess
            print('SymInitialize', dbg.SymInitialize(wt.HANDLE(hp), sympath.encode('mbcs'), False))
            dbg.SymLoadModuleEx(wt.HANDLE(hp), wt.HANDLE(ev.u.cp.hFile), None, None, ev.u.cp.base or 0, 0, None, 0)
        elif ev.code == LOAD_DLL_DEBUG_EVENT:
            buf = ctypes.create_unicode_buffer(600)
            k32.GetFinalPathNameByHandleW(wt.HANDLE(ev.u.dll.hFile), buf, 600, 0)
            name = buf.value.replace('\\\\?\\', '')
            r = dbg.SymLoadModuleEx(wt.HANDLE(hp), None, name.encode('mbcs'), None, ev.u.dll.base or 0, 0, None, 0)
            if not r:
                print('SymLoadModuleEx failed %x err %d' % (ev.u.dll.base or 0, ctypes.get_last_error()))
        elif ev.code == EXCEPTION_DEBUG_EVENT:
            code = ev.u.exc.rec.code
            if code == 0xC0000005:
                print('ACCESS VIOLATION at %016x, address %016x, first chance %d' % (
                    ev.u.exc.rec.addr or 0, ev.u.exc.rec.info[1], ev.u.exc.first))
                stack(hp, ev.tid)
                k32.TerminateProcess(wt.HANDLE(hp), 3)
                break
            if code not in (0x80000003, 0x4000001F):
                status = DBG_EXCEPTION_NOT_HANDLED
        elif ev.code == EXIT_PROCESS_DEBUG_EVENT:
            print('exit')
            break
        k32.ContinueDebugEvent(ev.pid, ev.tid, status)


main()
