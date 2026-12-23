# Loads libunicon with ctypes and calls a Unicon procedure that runs
# Unicon threads, from the main thread and from four Python threads.
import ctypes, sys, threading

lib = ctypes.CDLL(sys.argv[1])
V = ctypes.c_void_p
lib.unicon_load.restype = V
lib.unicon_load.argtypes = [ctypes.c_char_p]
lib.unicon_proc.restype = V
lib.unicon_proc.argtypes = [V, ctypes.c_char_p]
lib.unicon_int.restype = V
lib.unicon_int.argtypes = [ctypes.c_longlong]
lib.unicon_string.restype = V
lib.unicon_string.argtypes = [ctypes.c_char_p]
lib.unicon_getstring.restype = ctypes.c_char_p
lib.unicon_getstring.argtypes = [V, V]
lib.unicon_call.argtypes = [V, ctypes.POINTER(V), ctypes.c_int,
                            ctypes.POINTER(V)]
lib.unicon_getint.argtypes = [V, ctypes.POINTER(ctypes.c_longlong)]
lib.unicon_release.argtypes = [V]
lib.unicon_errortext.restype = ctypes.c_char_p

prog = lib.unicon_load(b"embedlib")
if not prog:
    sys.exit("unicon_load: " + lib.unicon_errortext().decode())

def call(name, arg):
    a = (V * 1)(arg)
    r = V()
    st = lib.unicon_call(lib.unicon_proc(prog, name), a, 1, ctypes.byref(r))
    lib.unicon_release(a[0])
    return st, r

st, r = call(b"greet", lib.unicon_string(b"Python"))
print("greet:", st, lib.unicon_getstring(r, None).decode())
lib.unicon_release(r)

st, r = call(b"shout", lib.unicon_string(b"Python"))
print("shout:", st, lib.unicon_getstring(r, None).decode())
lib.unicon_release(r)

def psum(n):
    st, r = call(b"psum", lib.unicon_int(n))
    v = ctypes.c_longlong()
    lib.unicon_getint(r, ctypes.byref(v))
    lib.unicon_release(r)
    return st, v.value

print("psum(10000):", psum(10000))
res = []
ts = [threading.Thread(target=lambda: res.append(psum(2000)))
      for _ in range(4)]
for t in ts:
    t.start()
for t in ts:
    t.join()
print("4 Python threads:", sorted(res))
