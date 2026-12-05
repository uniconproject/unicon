# Threat model

## What this project does and where untrusted input enters

Unicon is a general-purpose programming language: a translator and linker (`icont`, `unicon`), a virtual machine
(`iconx`) with a large run-time system written in C, an optimizing compiler (`iconc`), and libraries and tools
written in Unicon itself.

A Unicon program is trusted. It is code its user chose to run, and the language lets it do anything its user
could: run commands with `system()` or a pipe, load shared libraries with `loadfunc()`, open any file or socket.
None of that is a vulnerability.

What is not trusted is the *data* a program handles. The run-time system must stay memory-safe whatever values a
program passes to a built-in function or operator, and whatever arrives from outside:

- network peers: sockets (TCP, UDP, multicast, raw), TLS, SSH, and the messaging facilities
  (HTTP, HTTPS, POP, SMTP, finger) in `src/libtp` and `src/runtime/rmsg.r`;
- file contents: text, compressed (`"z"`) files, dbm databases, and image files (GIF, BMP, PNG, JPEG, XBM, XPM)
  read by the graphics facilities;
- strings a program passes on from its own input, such as file names, URLs, window attributes, color and font
  names, patterns and regular expressions, and numbers used as sizes and subscripts.

The second boundary is the tool chain. Translating, linking or compiling a source file must not run code or
corrupt memory because of what the file contains or what it is named. Source files, `link` and `$include`
names, and command-line file names are untrusted input to `unicon`, `icont`, `iconc` and the preprocessor.

## Components that matter most / least

Most:

- `src/runtime` - the virtual machine, built-in functions and operators, allocator and garbage collector, and
  all I/O (`fsys.r`, `rposix.r`, `rsys.r`, `rmsg.r`, `rcrypto.ri`, the `rwin*`/`rx*` graphics files).
- `src/libtp` - the HTTP, POP, SMTP and finger clients and the URI parser.
- `src/icont`, `src/common`, `src/preproc` - translator, linker, shared path handling, preprocessor.
- `uni/unicon` - the compiler front end, which is itself a Unicon program and builds shell command lines.

Less, but in scope:

- `src/iconc` (the optimizing compiler) and `src/rtt` (a build-time tool).
- `uni/lib`, `uni/gui`, `uni/xml`, `uni/ulsp` and the other libraries and tools written in Unicon. These cannot
  have memory errors of their own; look for injection and for trust placed in remote input.
- `ipl/cfuncs` and `plugins/` - optional loadable C functions.

Out of scope:

- `src/gdbm` is a vendored copy of GNU dbm. A fault in it belongs upstream, unless it comes from how Unicon
  calls it.
- The Windows and macOS back ends cannot be built or run in this image. Findings there from reading the code are
  welcome but should say that they were not reproduced.

## How to exercise it

- `/src/bin` is on `PATH`. `unicon prog.icn` builds an executable `prog`; `unicon -s prog.icn -x args` builds
  and runs. `icont` translates and links without the Unicon front end.
- `/src-asan/bin/iconx prog` runs a program under AddressSanitizer and UndefinedBehaviorSanitizer. Set
  `ASAN_OPTIONS=detect_leaks=0`: the run-time system does not free everything at exit.
- `cd /src/tests && make Test` runs the regression tests; each directory under `tests/` can be run on its own
  with `make`. Tests are `.icn` programs with expected output in a `stand/` directory or beside them.
- Graphics need a display: `xvfb-run -a prog`.
- `function()` generates the name of every built-in function, and `proc(name)` gives the function itself, which
  makes it easy to call all of them with chosen arguments from one Unicon program. `&error := 1` turns a
  run-time error into failure so that such a program keeps going.
- A network peer can be a small local server on 127.0.0.1; there is no Internet access.

## How you rate severity

- Critical: memory corruption or command execution caused by a network peer or by the contents of a file, in a
  program that uses the documented facilities in the ordinary way.
- High: memory corruption or command execution that needs a program to pass an untrusted string or number to a
  built-in function (a file name, URL, attribute, size or subscript). Anything in the tool chain that runs code
  or corrupts memory because of a source file's contents or name. A TLS connection that accepts a peer it
  should reject.
- Medium: an out-of-bounds read with no write. A crash, hang or unbounded allocation that a network peer or a
  file can cause. Memory corruption that only a malformed ucode (`.u`) file can reach.
- Low: a crash that needs arguments no real program would pass, with nothing to suggest it can be more than a
  crash. Signed integer overflow with no memory consequence.

## Anything to leave alone

- Do not report that a program can run commands, load libraries, read or write files, or open connections. That
  is the language. Likewise `system()`, pipe (`"p"`) mode and `loadfunc()` doing what they are documented to do.
- Do not report an icode file (a compiled program) that crashes the virtual machine because its instructions are
  malformed. An icode file is a program and is as trusted as one.
- Do not report run-time errors as such. A run-time error with a number and a traceback is the language's
  defined response to a bad value, not a crash. Error 302 (memory violation) and anything a sanitizer reports
  are different and are in scope.
- Memory still allocated at exit is not a leak worth reporting.
