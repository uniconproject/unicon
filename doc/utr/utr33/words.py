import ctypes
words = ctypes.CDLL("./libwords.so")
words.count.restype = ctypes.c_long
words.count.argtypes = [ctypes.c_char_p]
words.longest.restype = ctypes.c_char_p
words.longest.argtypes = [ctypes.c_char_p]
s = b"Unicon is called from Python here"
print(words.count(s), "words, longest", words.longest(s).decode())
