:title: Calling Unicon from C and Other Languages
:author: Jafar Al-Gharaibeh
:trnumber: 33
:date: December 2026
:copyright: 2026, Jafar Al-Gharaibeh
:organization: Unicon Project
:contact: http://unicon.org
:abstract: This report describes libunicon, the Unicon run-time
   system built as a shared library, and the two ways other
   programs use it. A Unicon source file may declare C prototypes
   for its procedures with $export; unicon -shared then builds a
   shared library in which each declared procedure is an ordinary
   C function, together with a header, so that C, Python, Go and
   any language with a C foreign function interface call Unicon
   procedures as they call C. A C program may also use the
   library's C interface directly: it loads a Unicon program,
   builds and inspects Unicon values through handles, and calls
   procedures, built-in functions and operators. Run-time errors,
   failure and calls of exit() return to the caller with a status;
   the host process continues. Any host thread may call into the
   library, and Unicon threads run alongside. libunicon is built
   only when configured with --enable-libunicon; iconx and
   ordinary Unicon programs are unaffected.
:keywords: Unicon, embedding, shared library, libunicon, $export,
   unicon -shared, C, Python, Go, technical report.
:docclass: report

.. _sec-intro:

1. Introduction
===============

Unicon programs call C through the foreign function interface of
UTR 31 :cite:`UTR31`. This report covers the opposite direction:
a program written in C, or in a language that can call C, calls
Unicon procedures. The Unicon code runs in the caller's process,
on the caller's threads, with the full run-time system: strings,
structures, generators, string scanning, threads and garbage
collection.

Two interfaces are provided:

- **$export and unicon -shared** (:ref:`section 3 <sec-export>`).
  A prototype placed in the Unicon source names a procedure and
  its C types. The translator builds a shared library with one C
  function per prototype and a header that declares them. The
  caller needs no knowledge of Unicon values.

- **The C interface** (:ref:`section 4 <sec-api>`). The header
  ``unicon.h`` declares functions that load a program, create and
  read Unicon values, and call any procedure, built-in function
  or operator. This interface handles values of every type,
  including lists, tables and records.

Both rest on the same library, ``libunicon.so``, and follow the
same rules for threads (:ref:`section 5 <sec-threads>`) and for
errors and termination (:ref:`section 6 <sec-errors>`). The report
follows the format of the Unicon Technical Reports
:cite:`Jeffery:UTR15`.

.. _sec-summary:

1.1 Summary
-----------

The additions to the language, the translator, the build and the
C interface, each described in the section given.

**Directive**

- ``$export "prototype [as cname]"`` declares the C prototype
  under which a procedure is exported by ``unicon -shared``, and
  makes the procedure invocable; in a program built without
  ``-shared`` it has no other effect
  (:ref:`section 3.2 <sec-export-syntax>`).

**Translator and build options**

- ``unicon -shared`` translates and links the program and builds
  a shared library, one C function per ``$export``, with a header
  that declares them; ``-o`` names the library
  (:ref:`section 3.5 <sec-export-build>`).
- ``configure --enable-libunicon`` builds libunicon,
  ``rt/lib/libunicon.so`` and the static ``rt/lib/libunicon.a``,
  and its header ``rt/include/unicon.h``
  (:ref:`section 2 <sec-build>`).
- ``configure --host=... --with-native-unicon=DIR`` builds
  libunicon alone for another system, such as Android, with the
  tools of the native build in ``DIR``
  (:ref:`section 2.2 <sec-build-cross>`).

**C interface** (``unicon.h``, :ref:`section 4 <sec-api>`)

- Types: ``unicon_program``, a loaded program; ``unicon_value``,
  a handle to a Unicon value; ``unicon_options``, the options of
  ``unicon_init()`` (``quiet``, ``signals``, ``progname``).
- Outcomes: ``UNICON_OK``, ``UNICON_FAIL``, ``UNICON_ERROR`` and
  ``UNICON_EXIT``.
- ``unicon_init()``, ``unicon_close()``: start and end the
  run-time system.
- ``unicon_load()``, ``unicon_load_memory()``: load a program from
  an icode file or from icode in memory.
- ``unicon_proc()``, ``unicon_global()``: find a procedure,
  built-in function or operator, or the value of a global
  variable.
- ``unicon_call()``: call a procedure, function or operator.
- ``unicon_null()``, ``unicon_int()``, ``unicon_real()``,
  ``unicon_string()``, ``unicon_stringn()``, ``unicon_list()``,
  ``unicon_copy()``: make values.
- ``unicon_type()``, ``unicon_isnull()``, ``unicon_getint()``,
  ``unicon_getreal()``, ``unicon_getstring()``, ``unicon_image()``,
  ``unicon_size()``, ``unicon_index()``, ``unicon_subscript()``:
  read values.
- ``unicon_release()``: release a handle.
- ``unicon_status()``, ``unicon_errornumber()``,
  ``unicon_errortext()``, ``unicon_errorvalue()``,
  ``unicon_exitstatus()``: the outcome of the calling thread's last
  call.

.. _sec-build:

2. Building libunicon
=====================

libunicon is enabled at configuration time:

.. code-block:: sh

   ./configure --enable-libunicon
   make

The option compiles a second, position-independent copy of the
interpreter's run-time system and links it as
``rt/lib/libunicon.so``; the header is ``rt/include/unicon.h``.
``make install`` installs both with the rest of the run-time
library. iconx is built from the same sources and is unaffected,
so programs run with iconx, and programs compiled with iconc,
behave exactly as in a build without the option.

The library requires concurrency support, which is enabled by
default, and is available on Linux, the BSDs and Android.
Configuring with ``--enable-libunicon`` on another platform is an
error.

A C program that uses the C interface includes ``unicon.h`` and
links with the library:

.. code-block:: sh

   cc -I$RT/include -o host host.c -L$RT/lib -lunicon -Wl,-rpath,$RT/lib

where ``$RT`` is the ``rt`` directory of the build or of the
installation. In a build configured with a sanitizer, such as
``--enable-tsan``, a program that links libunicon is compiled
with the same ``-fsanitize`` options; ``$RT/lib/libunicon.flags``
lists them, and ``unicon -shared`` adds them itself.

.. _sec-build-static:

2.1 The Static Library
----------------------

The build also keeps the library as ``rt/lib/libunicon.a``, for a
program that is linked in one piece. The archive holds the
run-time system and the helper libraries it is built with. The
libraries it was configured with, such as zlib, follow it on the
link line; ``rt/lib/libunicon.libs`` lists them, with the
directories they were found in:

.. code-block:: sh

   cc -I$RT/include -o host host.c $RT/lib/libunicon.a \
      $(cat $RT/lib/libunicon.libs)

Among them is ``-rdynamic``, which a C function that the Unicon
program loads with ``loadfunc()`` needs to call the library.

Only the C interface and the entry points of such functions are
visible in the archive, as in the shared library, so a program
can use any other name for its own.

.. _sec-build-cross:

2.2 Cross Builds
----------------

libunicon is built for a system other than the build machine in
a second build directory, configured for that system with
``--host`` and given the build directory of a native Unicon. Both
are build directories outside the source tree:

.. code-block:: sh

   mkdir native && cd native
   ../unicon/configure && make              # the native build
   mkdir ../arm64 && cd ../arm64
   ../unicon/configure --host=aarch64-linux-android \
      CC=$NDKBIN/aarch64-linux-android29-clang \
      CXX=$NDKBIN/aarch64-linux-android29-clang++ \
      AR=$NDKBIN/llvm-ar RANLIB=$NDKBIN/llvm-ranlib \
      --enable-libunicon --with-native-unicon=$PWD/../native \
      --disable-graphics
   make

With ``--with-native-unicon`` the build makes libunicon and
nothing else: no iconx, translator or library. It compiles with
the cross compiler and runs one tool, the native build's
``urtt``. Every link is made by ``CC`` with ``CFLAGS`` and
``LDFLAGS``; an option that picks the machine, such as
``--target`` or ``--sysroot``, goes in ``CC`` or in ``CFLAGS``.
The translator of the native build produces the icode that the
library loads. Icode is the same on all 64-bit
little-endian systems, and a cross build is for these only:
``configure`` refuses others. Both builds are configured with
``--enable-unicode``, or neither. ``make install`` installs the
library and its header.

The C++ compiler, ``CXX``, is needed only for text in 3D windows.
``objcopy``, which makes the static library, is taken from where
``AR`` is; ``make OBJCOPY=...`` names another.

**Android** (API level 29, Android 10, or later). An app loads
its library with ``dlopen()``, so the library's thread-local
variables use the dynamic model there. A library that ``configure``
is to use, such as SDL3 for graphics, has to be built for Android
too and named with its option, ``--with-SDL3=DIR``;
``PKG_CONFIG_LIBDIR`` keeps ``pkg-config`` from finding those of
the build machine.

.. _sec-export:

3. Exporting Procedures with $export
====================================

.. _sec-export-example:

3.1 An Example
--------------

The program below counts the words of a string, finds the
longest, and computes the mean word length. Each ``$export``
line gives the C prototype under which a procedure is called
from outside Unicon.

.. literalinclude:: utr33/words.icn
   :language: unicon

``unicon -shared`` builds the library and its header:

.. code-block:: sh

   unicon -shared words.icn

The result is ``libwords.so`` and ``words.h``. The option ``-o``
names the library; the header takes the library's base name with
``lib`` and the extension removed. The library's name should not
be one that the system already has: ``m.icn`` gives ``libm.so``,
the name of the C mathematics library. The header declares the
three functions and includes ``unicon.h``:

.. code-block:: c

   long count(const char *text);
   const char *longest(const char *text);
   double mean_length(const char *text);

A C program calls them as any other C functions:

.. literalinclude:: utr33/words_host.c
   :language: c

.. code-block:: sh

   cc -I$RT/include -o words_host words_host.c \
      -L. -lwords -L$RT/lib -lunicon -Wl,-rpath,.:$RT/lib

The program prints::

   9 words, longest "quick", mean length 3.89
   empty text: mean_length failed

``mean_length`` fails on empty text, because ``0 < n`` fails; the
C function returns 0, and ``unicon_status()`` reports the failure
(:ref:`section 3.4 <sec-export-status>`). A program that does not
call the functions of ``unicon.h`` needs only ``-lwords``, since
the library records where libunicon is.

From Python, ``ctypes`` loads the library directly:

.. literalinclude:: utr33/words.py
   :language: python

.. code-block:: none

   6 words, longest Unicon

From Go, ``cgo`` uses the header:

.. literalinclude:: utr33/words.go
   :language: go

``go build`` needs a ``go.mod`` file beside the Go source, which
``go mod init`` writes:

.. code-block:: sh

   go mod init words
   CGO_CFLAGS=-I$RT/include go build -o words .

.. code-block:: none

   7 words, longest procedure

From Unicon, the foreign function interface of UTR 31 declares the
same prototypes (:ref:`section 3.6 <sec-export-unicon>`):

.. literalinclude:: utr33/words_caller.icn
   :language: unicon

.. code-block:: none

   5 words, longest through, mean length 5.0

Any language that calls C functions in a shared library calls the
exported procedures the same way.

.. _sec-export-syntax:

3.2 Prototypes
--------------

The form of the directive is

.. code-block:: none

   $export "result name(type [param], ...) [as cname]"

``name`` is a procedure of the program. ``as cname`` gives the C
function a different name; without it the C function has the
procedure's name. For example,

.. code-block:: unicon

   $export "int byte_at(const char *s, int i) as wrap_byte"

exports the procedure ``byte_at`` as the C function
``wrap_byte``. A prototype with no parameters may be written with
``()`` or ``(void)``. Parameter names are optional and are copied
to the header; each must differ from the others and from the
keywords of C and C++, since the header serves both languages.

``$export`` makes the procedure invocable, so the linker keeps it
even when no Unicon code calls it. A program built without
``-shared`` is otherwise unaffected: the directive has no other
effect on the icode, and the same source runs with iconx.

C names that begin with ``unicon_`` are reserved for the library
and its generated code, and the keywords of C and C++ and
``main`` cannot name an exported function. Nor can a name that
the C library, libunicon or a library that libunicon links
already defines, such as ``free`` or ``rename``: the exported
function would replace that one in every program that loads the
library. ``unicon -shared`` reports such a name, with its file
and line, before it builds anything, and ``as`` gives the
procedure another C name.

In a file that declares a ``package``, ``name`` is a procedure of
that package, written without the package's prefix; the C name is
the same unless ``as`` gives another. The ``package`` declaration
comes before the ``$export`` lines.

``unicon -shared`` reads ``$export`` lines in the source files
named on its command line. A ``.u`` file that is linked in, with
``link`` or on the command line, contributes procedures but not
prototypes, so a procedure of a library module is exported by an
``$export`` line in one of the source files.

.. _sec-export-types:

3.3 Types
---------

Each parameter is converted to a Unicon value before the call,
and the procedure's result is converted to the C result type
after it:

- **Integers.** ``char``, ``short``, ``int``, ``long`` and
  ``long long``, signed or unsigned, ``bool`` and ``_Bool``,
  ``size_t``, ``ssize_t``, ``intptr_t``, ``uintptr_t``, and
  ``int8_t`` through ``uint64_t`` are Unicon integers. A result
  is converted as Unicon converts to an integer, so a string
  such as ``"12"`` is accepted, and is then cast to the C type,
  as C converts a ``long long``. Unsigned types that may exceed
  ``long long`` (``unsigned long``, ``unsigned long long``,
  ``size_t``, ``uintptr_t`` and ``uint64_t``) pass values above
  ``LLONG_MAX`` as large integers, and accept large integers up
  to their maximum as results. A result of another integer type
  that does not fit in a ``long long`` does not convert
  (:ref:`section 3.4 <sec-export-status>`).

- **Reals.** ``float`` and ``double`` are Unicon reals.

- **Strings.** ``char *`` and ``const char *`` are Unicon
  strings; a NULL argument is ``&null``. A string result is
  declared ``const char *`` in the header. It remains valid until
  the same thread calls another exported function of the library
  that returns a string, or ends, so a caller that keeps it copies
  it. A C string ends at its first NUL byte, so a result that
  contains NUL bytes is seen up to the first; such data is better
  passed as a ``unicon_value`` and read with
  ``unicon_getstring()``. The bytes cross unchanged in both
  directions, and an argument is a byte string
  (:ref:`section 4.2 <sec-api-values>`).

- **Unicon values.** ``unicon_value`` passes a handle of the C
  interface (:ref:`section 4.2 <sec-api-values>`) in either
  direction. An argument is not consumed; a result is a new
  handle that the caller releases with ``unicon_release()``.
  This type lets exported functions accept and return lists,
  tables, records and other structures.

- **void** is allowed as a result type; the procedure's result,
  if any, is discarded.

Other types, including pointers other than strings, are reported
as errors by the preprocessor.

.. _sec-export-status:

3.4 Outcomes
------------

A call of an exported function does not end the process when the
procedure fails, raises a run-time error, or calls ``exit()`` or
``stop()``. The function returns 0, or NULL for a string or
``unicon_value`` result, and ``unicon_status()`` gives the outcome:

- ``UNICON_OK``: the procedure produced a result.
- ``UNICON_FAIL``: the procedure failed, or its result did not
  convert to the C result type.
- ``UNICON_ERROR``: a run-time error ended the call.
  ``unicon_errornumber()``, ``unicon_errortext()`` and
  ``unicon_errorvalue()`` describe it. A program that cannot be
  loaded, for example because the process already holds another
  program (:ref:`section 4.1 <sec-api-life>`), gives
  ``UNICON_ERROR`` on every call, with the reason in
  ``unicon_errortext()``. So does a call whose arguments cannot be
  made for lack of memory; the procedure is then not called.
- ``UNICON_EXIT``: the program called ``exit()`` or ``stop()``;
  ``unicon_exitstatus()`` gives the status.

The outcome belongs to the calling thread. A caller that cannot
tell a legitimate 0 from a failed call reads ``unicon_status()``
after each call.

.. _sec-export-build:

3.5 The Generated Library
-------------------------

``unicon -shared`` translates and links the program to icode as
usual, then writes C source that contains the icode as an array,
one C function per prototype, and a header, and compiles that
source into a shared library linked with libunicon. The program
is loaded the first time any of its functions is called, from
whichever thread calls first; the program's ``main`` procedure,
if any, is not run. A load that fails is attempted again by the
next call.

Before it finishes, ``unicon -shared`` runs a check program,
built from the same C source, that loads the icode and looks up
every exported procedure. A prototype that names no procedure of
the program is reported with its file and line, for example

.. code-block:: none

   File prog.icn; Line 3: $export: no procedure named nope

and no library is built; the same holds when the header or the
library does not compile, or the check fails. The library and
its header are built under temporary names and take their own
only when the build is complete, so a build that fails leaves an
earlier library and header as they are. A header of the same
name that ``unicon -shared`` did not write is left as it is and
stops the build. ``-shared`` cannot be
combined with ``-c``, ``-C`` or ``-x``, and requires a build
configured with ``--enable-libunicon``.

.. _sec-export-unicon:

3.6 Calling a Library from Unicon
---------------------------------

A Unicon program run by iconx, or compiled with iconc, calls an
exported library through the foreign function interface of
UTR 31 :cite:`UTR31`, with ``$C`` declarations or ``loadfunc()``
and the prototypes of the library's header. The calling program
and the library's program run on separate run-time systems in one
process, each with its own heap, globals, keywords and error
handling. Values pass between them only as the C types of the
prototypes; a function with a ``unicon_value`` parameter or
result cannot be declared. The functions of ``unicon.h``, such as
``unicon_status()``, can be declared in the same way to read the
outcome of the last call.

libunicon exports only the functions of ``unicon.h`` and the
run-time entry points that C functions in the loadfunc
convention call, and its own references never leave the library,
so the two run-time systems do not interfere. A C function in the
loadfunc convention reaches the run-time system by name,
however, and in such a process the names belong to the calling
program. When the library's program loads such a function,
``loadfunc()`` reports error 205 instead. C functions that the
library's program loads with a prototype are not affected.

.. _sec-api:

4. The C Interface
==================

``unicon.h`` declares the interface. The example below loads a
program, passes it a list of strings, and reads back a list of
two-element lists.

.. literalinclude:: utr33/tally.icn
   :language: unicon

.. literalinclude:: utr33/tally_host.c
   :language: c

.. code-block:: sh

   unicon -s -o tally tally.icn
   cc -I$RT/include -o tally_host tally_host.c \
      -L$RT/lib -lunicon -Wl,-rpath,$RT/lib

The host prints::

   red 3
   green 2
   blue 1
   error 116: invalid type to element generator; offending value &null

The second call passes ``&null``, which ``tally`` cannot generate
from; the run-time error, with its traceback, is also written to
standard error (:ref:`section 6 <sec-errors>`).

.. _sec-api-life:

4.1 Loading a Program
---------------------

.. code-block:: c

   int unicon_init(const unicon_options *opts);
   unicon_program unicon_load(const char *path);
   unicon_program unicon_load_memory(const void *icode, size_t size);
   void unicon_close(void);

``unicon_init()`` starts the run-time system. It is optional: the
first ``unicon_load()`` calls it with the defaults. Its options
are:

- ``quiet``: run-time errors and tracebacks are not written to
  standard error. The error is still reported to the caller.
- ``signals``: the run-time system installs its handlers for
  ``SIGSEGV`` and ``SIGFPE``. By default the host's handlers are
  left in place.
- ``progname``: the value of ``&progname``; the default is
  ``"unicon"``.

``unicon_load()`` loads an icode file, as produced by ``unicon``,
and ``unicon_load_memory()`` loads icode held in memory. Each
returns the program, or NULL with ``unicon_errortext()``
describing the problem. Loading does not run ``main``; the
program's procedures run only when they are called.

The library holds one program per process. A second load is an
error. A load that fails before the icode file's header is read,
because the file is missing or is not icode, leaves the library
free to load another file; a load that fails after that point
leaves it unable to load a program. ``unicon_close()`` does nothing: the run-time system
remains until the process ends, and handles remain valid. A
library built with ``unicon -shared`` holds its program in the
same way, so a process uses one such library, or the C interface
with one program, but not both.

.. _sec-api-values:

4.2 Values and Handles
----------------------

A Unicon value reaches C as a ``unicon_value``, a handle. The
garbage collector treats every handle as a root, so the value
stays alive, and the handle valid, until the host releases it
with ``unicon_release()``. Every function that returns a
``unicon_value`` returns a new handle. Releasing NULL is
allowed.

Values are made with:

.. code-block:: c

   unicon_value unicon_null(void);
   unicon_value unicon_int(long long i);
   unicon_value unicon_real(double r);
   unicon_value unicon_string(const char *s);
   unicon_value unicon_stringn(const char *s, size_t len);
   unicon_value unicon_list(const unicon_value *items, int n);
   unicon_value unicon_copy(unicon_value v);

``unicon_string()`` and ``unicon_stringn()`` copy the bytes;
``unicon_stringn()`` accepts NUL bytes. ``unicon_list()`` makes a
list of the given values; the host still owns, and releases, the
item handles. ``unicon_copy()`` returns a second handle to the
same value; it does not copy a structure.

Values are read with:

.. code-block:: c

   const char *unicon_type(unicon_value v);
   int unicon_isnull(unicon_value v);
   int unicon_getint(unicon_value v, long long *i);
   int unicon_getreal(unicon_value v, double *r);
   const char *unicon_getstring(unicon_value v, size_t *len);
   const char *unicon_image(unicon_value v);
   long long unicon_size(unicon_value v);
   unicon_value unicon_index(unicon_value v, long long i);
   unicon_value unicon_subscript(unicon_value v, unicon_value key);

``unicon_type()`` and ``unicon_image()`` give the results of
``type(v)`` and ``image(v)``. ``unicon_getint()``,
``unicon_getreal()`` and ``unicon_getstring()`` convert as Unicon
does, so the string ``"12"`` reads as the integer 12; the first
two return 0 when the value does not convert, and the third
returns NULL. A string is terminated with a NUL byte, and its
length, which may include NUL bytes, is stored through ``len``
when ``len`` is not NULL. Text returned by these functions belongs
to the handle and remains valid until the handle is released.

``unicon_size()`` is ``*v``, or -1 when the value has no size.
``unicon_index()`` is ``v[i]`` and ``unicon_subscript()`` is
``v[key]``, so they read lists, records, strings and tables; both
return NULL when the subscript fails or is an error. These
functions report no error message: an error, such as the size of
``&null``, is their answer, and ``unicon_status()`` gives its
number and text.

When there is no memory for a value or its text, a function that
makes or reads it returns NULL, 0 or -1 in the same way, and
``unicon_status()`` is ``UNICON_ERROR``. As an argument, that NULL
would be ``&null``, so a host checks the values it makes before it
passes them on.

A string crosses the interface as bytes. In a build with Unicode
strings (``--enable-unicode``) :cite:`UTR25`, a string
made by the host is a byte string, as program arguments are, and
``unicon_getstring()`` returns the UTF-8 bytes of a Unicode string,
or of a cset with members above 255, with their number in ``len``.
``unicon_size()`` and ``unicon_index()`` are Unicon operations: they
count bytes in a byte string and characters in a Unicode string. A
host that passes text to be handled by character calls ``unicode()``
on it:

.. code-block:: c

   unicon_value uc = unicon_proc(prog, "unicode");
   unicon_value s = unicon_string("café");   /* unicon_size(s) is 5 */
   unicon_value t;
   unicon_call(uc, &s, 1, &t);               /* unicon_size(t) is 4 */

A Unicon procedure can do the same with its own arguments, such as
the strings that reach an exported procedure. Without
``--enable-unicode``, ``unicon_proc()`` returns NULL for
``"unicode"``.

``unicon_global()`` returns the value of a global variable of the
program, or NULL if there is none.

.. _sec-api-call:

4.3 Calling
-----------

.. code-block:: c

   unicon_value unicon_proc(unicon_program prog, const char *name);
   int unicon_call(unicon_value proc, const unicon_value *args,
                   int nargs, unicon_value *result);

``unicon_proc()`` finds a procedure of the program, a built-in
function or an operator by name. A procedure is found only if the
linker kept it: one that the program never calls must be declared
``invocable``, which ``$export`` does. ``unicon_global()`` serves
the same purpose for procedure values held in globals.

``unicon_call()`` calls ``proc`` with ``nargs`` arguments. Its
result is ``UNICON_OK``, ``UNICON_FAIL``, ``UNICON_ERROR`` or
``UNICON_EXIT``, as in :ref:`section 3.4 <sec-export-status>`. On
``UNICON_OK`` the result is stored in ``*result`` as a new
handle; otherwise ``*result`` is NULL. ``result`` may be NULL when
the caller has no use for the value.

An operator takes as many operands as it is given arguments, so
the handle from ``unicon_proc(prog, "-")`` computes ``-x`` with
one argument and ``x - y`` with two.

A call produces at most one result. When the procedure is a
generator, ``unicon_call()`` returns its first result and the
generator is not resumed; to obtain a sequence, the Unicon side
returns a list.

.. _sec-api-status:

4.4 Outcomes
------------

.. code-block:: c

   int unicon_status(void);
   int unicon_errornumber(void);
   const char *unicon_errortext(void);
   unicon_value unicon_errorvalue(void);
   int unicon_exitstatus(void);

These functions describe the calling thread's most recent
outcome. ``unicon_call()``, ``unicon_load()`` and
``unicon_load_memory()`` always set it. The other functions set
it only when they do not succeed, so a host may examine the
result of a call with ``unicon_getint()``, ``unicon_image()`` and
the like, and still read the outcome of the call afterwards.

After ``UNICON_ERROR``, ``unicon_errornumber()`` is the run-time
error number, ``unicon_errortext()`` its message, and
``unicon_errorvalue()`` a new handle to the offending value, or
NULL when the error has none. After ``UNICON_EXIT``,
``unicon_exitstatus()`` is the status given to ``exit()`` or
``stop()``. ``unicon_errortext()`` also describes a failed load.

.. _sec-threads:

5. Threads
==========

Any host thread may call any function of the library. A host
thread that the run-time system has not seen receives a thread
state and an evaluation stack of its own on its first call, and
Unicon code runs on the host thread itself. Calls from different
host threads run in parallel, as Unicon threads do, and share the
program's globals; Unicon's mutexes and critical regions apply
to them.

Between calls, a host thread is not counted as a running thread
of the program, as a Unicon thread in a blocking system call is
not. Garbage collections and the program's own threads therefore
never wait for a host thread that is busy elsewhere. Handles held
by such a thread remain valid across collections.

Each host thread's evaluation stack has the size of the main
thread's, so recursion reaches the same depth on every thread.
When a host thread that has called the library exits, its memory
regions return to the program for reuse. Its evaluation stack and
thread state are freed by the next garbage collection; once 32
host threads have exited since the last one, the next call starts
a collection, so a host that starts and ends many threads does not
accumulate their stacks.

Some languages move their tasks between operating system threads.
Each call is complete when it returns, so this does not affect
calls; a Go program that calls the library from many goroutines
creates a thread state for each thread that the Go scheduler
uses, and ``runtime.LockOSThread()`` keeps a goroutine that makes
many calls on one thread.

A procedure called from the host may create Unicon threads with
``thread`` or ``spawn()``. They continue to run after the call
returns, and later calls may communicate with them, for example
through a global message queue.

Python threads call exported functions through ``ctypes`` in the
same way; ``ctypes`` releases the interpreter lock during a
foreign call, so several Python threads can run Unicon code at
once.

.. _sec-errors:

6. Errors and Termination
=========================

A run-time error that the program does not convert to failure
ends the call that raised it, not the process. ``&error`` converts
errors as it does in the program, including errors in a built-in
function or operator that the host calls directly with
``unicon_call()``. The error message
and traceback are written to standard error, unless the library
was initialized with ``quiet``, and the call returns
``UNICON_ERROR`` with the error's number, text and offending
value. The program remains loaded and may be called again.
An error that is never converted, such as an evaluation stack
overflow, ends the call whatever the value of ``&error``, and
leaves ``&error`` as it was.

A call of ``exit()`` or ``stop()`` likewise ends only the call.
Standard output is flushed, and the call returns
``UNICON_EXIT`` with the status. The program remains loaded.

An error or a call of ``exit()`` may end a call inside an
``initial`` clause or inside a handler set with ``trap()``. The
``initial`` clause is then done, as it is when the procedure
returns from inside it: later calls do not run it again, and
threads waiting for it continue. The handler runs again when its
signal next arrives.

Errors in the run-time system itself (``syserr``), and signals
such as ``SIGSEGV``, still end the process.

.. _sec-limits:

7. Limitations
==============

- **One program per process.** A process loads one program into
  libunicon, through ``unicon_load()``, ``unicon_load_memory()``
  or one library built with ``unicon -shared``. A calling program
  run by iconx or compiled with iconc is not counted
  (:ref:`section 3.6 <sec-export-unicon>`).

- **Platforms.** libunicon is built for Linux, the BSDs and
  Android only.

- **Generators.** A call yields the first result of a generator
  (:ref:`section 4.3 <sec-api-call>`).

- **Procedures must be kept.** ``unicon_proc()`` finds only
  procedures that the linker kept; declare others ``invocable``.

- **Errors in Unicon threads.** A run-time error or a call of
  ``exit()`` in a Unicon thread that the program created ends the
  process, as it does in iconx, whether or not a host call is
  waiting for that thread.

- **Errors inside critical regions.** An error that ends a call
  inside a ``critical`` region, or while the procedure holds a
  mutex it locked with ``lock()``, leaves the mutex locked.

- **Co-expressions.** A co-expression interrupted by an error
  that ends a call is not resumed; the program should not
  activate it again. A co-expression is activated only on the
  host thread that created it, as in a Unicon thread.

- **Calls back from C.** When a host call reaches C through the
  foreign function interface of UTR 31 and that C calls a Unicon
  procedure, an error that ends the host call leaks the memory
  that the callback holds.

- **$export and C code.** A program built with ``-shared`` may
  not contain ``$C`` blocks.

- **Result conversion.** An exported function whose procedure
  returns a value that does not convert to the C result type
  returns 0 or NULL with ``UNICON_FAIL``. String results end at
  their first NUL byte (:ref:`section 3.3 <sec-export-types>`).

- **Exported prototypes.** ``$export`` lines are read from the
  source files given to ``unicon -shared``, not from linked
  ``.u`` files (:ref:`section 3.2 <sec-export-syntax>`).

.. _sec-license:

License
=======

Permission is granted to copy, distribute and/or modify this
document under the terms of the GNU Free Documentation License,
Version 1.2 or any later version published by the Free Software
Foundation; with no Invariant Sections, no Front-Cover Texts, and
no Back-Cover Texts. The license is available at
`https://www.gnu.org/licenses/fdl-1.2.html <https://www.gnu.org/licenses/fdl-1.2.html>`_.

References
==========

.. bibliography:: utr33.bib
