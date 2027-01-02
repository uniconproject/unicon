:title: A Foreign Function Interface for Unicon
:author: Jafar Al-Gharaibeh
:author: Don Ward
:trnumber: 31
:date: October 2026
:copyright: 2026, Jafar Al-Gharaibeh and Don Ward
:abstract: Calling C from Unicon has required a hand-written
   wrapper for every function, in a calling convention specific
   to Unicon. This report describes a foreign function interface
   in two layers. In the first, loadfunc() accepts a third
   argument, the C prototype of a function in any shared library,
   and returns a procedure that calls the function through
   libffi, with no wrapper and no C compiler. In the second, C
   functions written in a $C block of a Unicon source file, or in
   a C file named by $include, are compiled by the translator and
   bound through the first layer. Integers of every width, reals,
   strings, numeric arrays and typed pointers are converted and
   range-checked. C structs map to records, and a procedure may be
   passed where C expects a pointer to a function. An optional
   argument of array() assigns a C element type to an array.
   Arrays created by array() are allocated outside the block
   region and never move, so C can operate on them in place and
   retain pointers into them; arrays created by list() remain in
   the block region. Other threads continue to run and to collect
   garbage while one thread executes C code. The interpreter and
   the compiler behave identically.
:keywords: Unicon, foreign function interface, FFI, C, libffi,
   loadfunc, inline C, arrays, garbage collection, threads,
   technical report.
:docclass: report

.. _sec-intro:

1. Introduction
===============

This report specifies the foreign function interface of Unicon:
its purpose, its use, its implementation and its current
limitations. It follows the format of the Unicon Technical
Reports :cite:`Jeffery:UTR15`.

The interface has two layers. The first is an optional third
argument of ``loadfunc()``: the C prototype of a function in a
shared library. The second is C source embedded in a Unicon
program, either in a ``$C`` block or in a ``.c`` or ``.h`` file
named by ``$include``; the translator compiles it and binds each
function through the first layer. Two extensions to arrays
support both layers: ``array(n, x, ctype)`` creates an array
whose elements have a C type, and arrays created by ``array()``
have a fixed address for their whole lifetime.

The language reference in *Programming with Unicon*
:cite:`Jeffery:PwU` documents ``loadfunc()``, ``array()``,
``$C``, ``$include`` and run-time error 220. This report adds the
rationale, the full semantics and worked examples.
:ref:`Section 1.1 <sec-summary>` lists the changes to the language.
:ref:`Section 2.1 <sec-oldnew>` compares the interface with the
earlier mechanisms and states when a C compiler is required.
The test suite is in ``tests/ffi`` and the example programs are
in ``uni/cint``.

All examples were run on Ubuntu 24.04 (x86_64, gcc 13.3). Their
output is reproduced verbatim unless the text notes that it is
abridged.

.. _sec-summary:

1.1 Summary of language changes
-------------------------------

The interface adds the following to the Unicon language. Each
entry refers to the section that specifies it.

.. list-table:: New and changed functions
   :header-rows: 1

   * - Function
     - Description
   * - ``loadfunc(lib, name, prototype)``
     - New optional third argument: the C prototype of function ``name`` in shared library ``lib``. Returns a procedure that calls the function through libffi and converts its arguments and result (:ref:`section 4 <sec-use>`). ``lib`` may be a path or a bare library name such as ``"m"`` or ``"c"`` (:ref:`section 4.6 <sec-libs>`). The two-argument form is unchanged.
   * - ``array(n, x, ctype)``
     - New optional third argument: a C numeric type, such as ``"uint8_t"`` or ``"float"``, for every element (:ref:`section 5.2 <sec-typed>`). Every array created by ``array()``, with or without a type, is allocated outside the block region and keeps its address for its whole lifetime (:ref:`section 5.1 <sec-arrays>`).

.. list-table:: New and changed keywords, symbols and features
   :header-rows: 1

   * - Name
     - Description
   * - ``&errno``
     - Also set after every call through a prototype, to the value of C's ``errno``; a nonzero value also sets ``&errortext`` (:ref:`section 4.8 <sec-errno>`).
   * - ``&features``
     - Generates ``"foreign function interface"`` in a build that includes libffi.
   * - ``_FFI``
     - Predefined preprocessor symbol in a build that includes libffi (:ref:`section 4.7 <sec-ffibuild>`).

.. list-table:: New and changed syntax
   :header-rows: 1

   * - Form
     - Description
   * - ``$C`` ... ``$Cend``
     - A block at the level of declarations, accepted by the standard translator for the interpreter and ``iconc`` (:ref:`section 7 <sec-cblocks>`). It may contain the three forms that follow. Each procedure that a block binds is invocable, so ``proc()`` finds it by name (:ref:`section 7.1 <sec-declare>`).
   * - ``library { prototype, prototype as name }``
     - Declares functions in a shared library; each becomes a procedure named after the function or after ``as`` (:ref:`section 7.1 <sec-declare>`).
   * - C function definitions
     - Compiled by the translator into ``prog-c.so`` and bound through their prototypes, or through the loadfunc convention when written as ``int f(int argc, descriptor argv[])`` (:ref:`sections 7.2 and 7.3 <sec-csource>`).
   * - ``struct tag (field, ...) as name``
     - Declares a record for a C struct, with the layout taken from the C headers (:ref:`section 7.5 <sec-structlines>`).
   * - ``$include "file.c"``, ``$include "file.h"``
     - Binds the functions of a C file or the prototypes of a header; a header's ``#define`` and ``enum`` constants become ``$define`` symbols (:ref:`section 7.4 <sec-cfiles>`).

.. list-table:: Prototype notation
   :header-rows: 1

   * - Form
     - Description
   * - C parameter and result types
     - Integers of every width, ``_Bool``, ``float``, ``double``, strings, typed pointers and numeric arrays, each converted and range-checked (:ref:`sections 4.2 to 4.4 <sec-protos>`).
   * - ``...``
     - Variable arguments, each typed by its value (:ref:`section 4.10 <sec-varargs>`).
   * - ``[ctype, value]``
     - After ``...``, passes ``value`` as the named C type (:ref:`section 4.10 <sec-varargs>`).
   * - ``struct name`` parameters and results
     - Passed as records (:ref:`section 4.11 <sec-structs>`).
   * - pointer-to-function parameters
     - Accept a Unicon procedure, which C may call during the call (:ref:`section 4.12 <sec-callbacks>`).

.. list-table:: New run-time errors and C macros
   :header-rows: 1

   * - Name
     - Description
   * - error 220
     - An array in use by a C call, or an array with a C element type, cannot become a list (:ref:`section 5.2 <sec-typed>`).
   * - error 205
     - Raised for a prototype that cannot be used, with ``&errortext`` naming the problem (:ref:`section 4.5 <sec-errors>`).
   * - ``LeaveRuntime()``, ``EnterRuntime()``
     - Macros in ``icall.h`` with which a loadfunc-convention function lets other threads collect during a long wait (:ref:`section 6 <sec-threads>`).


.. _sec-motivation:

2. Motivation and background
============================

**The two-argument loadfunc().** ``loadfunc(lib, name)``, which
Unicon inherits from Icon, loads a C function written to a
Unicon-specific convention:

.. code-block:: c

   int func(int argc, descriptor argv[]);

The function receives Unicon descriptors, converts them with the
macros of ``icall.h`` (``ArgInteger``, ``RetReal`` and others),
stores its result in ``argv[0]``, and returns 0 on success, -1 on
failure, or a run-time error number. This convention suits C
code that operates on Unicon values, and the libraries in
``plugins`` use it. It is ill suited to calling an existing C
function: each function requires a C wrapper that must be
written, compiled into a shared library, and installed where the
program can locate it.

**The original $C.** The ``$C`` ... ``$Cend`` block was designed
to generate those wrappers. It originated in a technical report
by U. Batchu :cite:`Batchu:CInterface` and was reimplemented by
Kostas Oikonomou as a literate program, ``cip.nw``
:cite:`Oikonomou:cip`, added to the distribution in 2012. A block
listed C object files and the prototypes of their functions; the
parser generated a wrapper for each function, invoked the C
compiler, and emitted a call to ``loadfunc()``.

Much of the present design derives from that work. The ``$C``
notation is retained: a library followed by the prototypes of
its functions in braces. The parser distinguished a ``const``
array parameter from a writable one and copied a modified C
array back into the Unicon list after the call, which remains
the behavior for lists passed as arrays
(:ref:`section 5.3 <sec-arrayargs>`). For each function, it
generated a Unicon procedure that loads the C function on its
first call, which is how a ``$C`` declaration is bound
(:ref:`section 7 <sec-cblocks>`). Oikonomou is also a co-author
of ``icall.h``, the macro set used by functions in the loadfunc
convention, including inline C that operates on Unicon values.

That implementation was not available from the standard
translator. The preprocessor recognized ``$C`` and invoked the
parser, but the parser was built only into a separate translator
with its own makefile; the standard translator rejected any
``$C`` block with run-time error 106. The parser supported a
small set of types (``int``, ``double``, ``char``, and arrays
followed by their size), compiled C as a side effect of
preprocessing, so that no tool could preprocess a program
without building it, and located the resulting library only
relative to the directory in which it was built.

**uniffi.** Brian Tiffin applied libffi to Unicon in 2016 and
2017, in the "Multilanguage" chapter of his book *Unicon
Programming* :cite:`Tiffin:UP`. His ``uniffi`` library provides
a loadfunc-convention function, ``native(name, type, args...)``,
that calls a C function by name. A constant specifies the result
type, and each argument's C type is inferred from its Unicon
value: an integer is passed as a ``long``, a real as a
``double`` and a string as a ``char *``. A list ``[value,
TYPE]`` overrides the inferred type of one argument, for
example to pass a real as a ``float`` or the address of a copy
of an integer. A second function, ``addLibrary()``, extends the
set of libraries searched. ``uniffi`` superseded an earlier
version that marshalled arguments in per-platform assembly; it
was not included in the Unicon distribution. It demonstrated
that libffi can replace a wrapper for any function, and its rule
that C never modifies a string in place is kept here: strings
are passed to C as copies, and C writes only into arrays and
records.

**Why libffi.** A C function can be called without a wrapper
when another component marshals the arguments according to the
platform's calling convention. libffi :cite:`libffi` provides
this for every ABI on which Unicon builds, from type
descriptions constructed at run time. Building on it has three
consequences:

- no wrapper is generated, so the first layer requires no C
  compiler, no build step and no installed artifacts;
- the prototype is the declaration from the library's header,
  a notation that C programmers already know;
- all conversions are performed by the run-time system, so type
  checking is uniform across functions.

libffi is a small library under the MIT license, packaged for
every platform in Unicon's CI.

.. _sec-oldnew:

2.1 Comparison with earlier mechanisms
--------------------------------------

.. list-table:: Earlier mechanisms and this interface
   :header-rows: 1

   * -
     - Earlier mechanisms
     - This interface
   * - Calling a function in an existing library
     - a C wrapper per function, written with ``icall.h``, compiled into a shared library and loaded with the two-argument ``loadfunc()``
     - ``loadfunc(lib, name, prototype)`` or a ``$C`` declaration; nothing is compiled (:ref:`section 4 <sec-use>`)
   * - ``$C`` blocks
     - supported only by a separately built translator; the standard translator reported error 106
     - supported by the standard translator, for the interpreter and ``iconc`` (:ref:`section 7 <sec-cblocks>`)
   * - Types
     - ``int``, ``double``, ``char``, and arrays followed by their size
     - integers of every width the C compiler provides, ``_Bool``, ``float``, ``double``, strings, typed pointers, numeric arrays, structs as records, pointers to functions, and ``...`` (:ref:`section 4.2 <sec-protos>`)
   * - Arrays
     - lists copied into a C array and back
     - arrays created by ``array()`` passed in place, optionally with a C element type; lists copied (:ref:`section 5 <sec-arrays>`)
   * - ``errno``
     - available only if a wrapper returned it
     - ``&errno`` after each call (:ref:`section 4.8 <sec-errno>`)
   * - Other threads
     - continue to run, but cannot collect garbage while a thread is in C
     - continue to run and collect garbage while a thread is in C (:ref:`section 6 <sec-threads>`)
   * - C files and headers
     - object files listed in a ``$C`` block
     - also ``$include`` of a ``.c`` or ``.h`` file, with header constants available as ``$define`` symbols (:ref:`section 7.4 <sec-cfiles>`)
   * - Location of a program's own C library
     - the directory in which it was built
     - the program's directory; system libraries by bare names such as ``"m"`` (:ref:`section 4.6 <sec-libs>`)

**When a C compiler is required.** The earlier mechanisms always
required one: every wrapper had to be compiled, and the original
``$C`` invoked the compiler during preprocessing. Under this
interface most programs require none:

- **Never:** a prototype passed to ``loadfunc()``, a ``$C``
  block that only declares library functions, a ``[type,
  value]`` list after ``...``, and ``$include`` of a header with
  no corresponding ``.c`` file, which yields only constants.
- **At translation time:** C code in a ``$C`` block, struct
  lines (:ref:`section 7.5 <sec-structlines>`), ``$include`` of
  a ``.c`` file or of a header with a corresponding ``.c`` file,
  and object files listed in a block. The translator invokes the
  compiler named by ``CC``, or the compiler that built Unicon,
  and links the C into ``prog-c.so`` in the program's directory
  (:ref:`section 7.6 <sec-howbuilt>`).
- **At run time:** never. The program requires ``prog-c.so`` if
  it contains C code, and libffi, which is part of Unicon's build
  (:ref:`section 4.7 <sec-ffibuild>`).

Any C compiler that builds shared libraries is suitable. The
code generated for struct lines uses ``_Alignof`` and therefore
requires C11, which current gcc and clang accept by default.

``iconc`` requires a C compiler for every program, as always; it
uses the same ``prog-c.so`` for C in a ``$C`` block. A program
with C in a ``$C`` block requires the compiler on every
translation, even when ``prog-c.so`` exists
(:ref:`section 10 <sec-portability>`).

**Compatibility.** The two-argument ``loadfunc()``, the
``icall.h`` macros and the libraries in ``plugins`` are
unchanged. A ``$C`` block in the original form, object files
followed by their prototypes in braces, is still accepted; the
original example programs in ``uni/cint`` still build.

.. _sec-principles:

3. Design principles
====================

**Two layers, the second built on the first.** Layer 1 calls a
function in an existing library, given its prototype. Layer 2
compiles C code embedded in the program and binds each function
through layer 1 using its own declaration. No code is generated
between the C function and the call, so the C compiler and the
interface agree on every type.

**Minimal new surface.** The interface adds no built-in function
and no syntax:

- ``loadfunc()`` accepts an optional third argument;
- ``array()`` accepts an optional third argument;
- ``$C`` ... ``$Cend`` retains its syntax and also accepts C
  source;
- ``$include`` of a ``.c`` or ``.h`` file reads the file as C,
  and a header's constants become ``$define`` symbols.

``loadfunc()`` is the existing entry point from Unicon into C: it
locates the library, keeps it open, and returns a procedure whose
calls pass through a glue routine. A call through a prototype
differs from a call in the loadfunc convention only in how
arguments and results are converted, so the prototype is a third
argument of ``loadfunc()`` rather than a new function.

**Pointers are values, not integers.** A C pointer is returned
as an external value that carries its C type. A program cannot
construct one by arithmetic, and cannot pass a ``FILE *`` where a
``sqlite3 *`` is declared.

**Nothing moves under C.** Data passed to a C function does not
move while the function runs. Strings are copied out of the
string region. An array is passed in place only when the
collector cannot move it during the call; otherwise C receives a
copy.

**The interpreter and the compiler behave identically.** A single
routine, ``ffi_dispatch()``, serves the glue of both ``iconx``
and programs compiled by ``iconc``. ``$C`` directives are
processed by the preprocessor, before the two paths diverge.

**Thread safety.** A bound procedure holds no state between
calls, so several threads may call it concurrently. The table of
open libraries and the registry of arrays outside the block
region are protected by their own mutexes. A thread executing C
does not delay a collection in other threads (:ref:`section 6
<sec-threads>`).

.. _sec-use:

4. Calling C functions with loadfunc()
======================================

4.1 A first example
-------------------

``loadfunc(lib, name, proto)`` loads the function ``name`` from
the library ``lib`` and returns a procedure. ``proto`` is the
function's C prototype.

.. literalinclude:: utr31/first.icn
   :language: unicon

::

   5.0
   6 14
   hello
   NO_SUCH_VARIABLE is not set
   U
   function hypot procedure

``"m"`` and ``"c"`` denote the math library and the C library,
regardless of their file names on the host
(:ref:`section 4.6 <sec-libs>`). The integers 3 and 4 are
converted to ``double``. A Unicon string is a sequence of bytes,
and the UTF-8 text of the source file is stored as written, so
``strlen()`` counts 14 bytes for the seven Arabic letters.
``getenv()`` returns NULL for an unset variable, and the call
fails. The value returned by ``loadfunc()`` is a procedure whose
image is that of a built-in function. The local variable
``getenv`` hides Unicon's built-in ``getenv()`` within ``main``.

.. _sec-protos:

4.2 Prototypes
--------------

A prototype is the C declaration of a single function: a result
type, an optional name, and a parenthesized parameter list.
Parameter names are optional, as is the function name: the
second argument of ``loadfunc()`` names the symbol, and a name in
the prototype is ignored. ``"int (int)"`` in the example above is
a complete prototype. An empty parameter list and ``(void)`` both
declare a function without parameters.

The supported types are:

- the integer types ``char``, ``short``, ``int``, ``long`` and
  ``long long``, signed and unsigned, ``_Bool`` (or ``bool``),
  and the names ``int8_t`` to ``uint64_t``, ``size_t``,
  ``ssize_t``, ``ptrdiff_t``, ``intptr_t``, ``uintptr_t``,
  ``intmax_t``, ``uintmax_t`` and ``time_t``;
- ``enum`` *name*, treated as ``int``;
- ``float`` and ``double``;
- ``char *``, a string;
- ``T *`` or ``T[]`` for any numeric type ``T``, an array;
- ``struct`` *name* and ``struct`` *name* ``*`` when the prototype
  specifies the struct's layout, a record
  (:ref:`section 4.11 <sec-structs>`);
- a pointer to a function, as a parameter, which accepts a
  Unicon procedure (:ref:`section 4.12 <sec-callbacks>`);
- any other pointer, such as ``FILE *``, ``struct tm *``,
  ``void *`` or ``char **``;
- ``void``, as a result type.

``const``, ``volatile`` and ``restrict`` are accepted. ``const``
has one effect: a ``const`` array parameter is not copied back
(:ref:`section 5.3 <sec-arrayargs>`). An array size between
brackets is ignored.

Only the type names listed above are recognized. Any other name
is error 205 (``unknown type``), except before ``*``, where it
names an opaque pointer type. Types and type sizes are those of
the C compiler that built Unicon: ``long`` occupies 8 bytes on
64-bit Linux and macOS and 4 on Windows, and the signedness of
plain ``char`` follows the platform.

A prototype may declare at most 32 parameters. It may end with
``...`` after at least one parameter, for a function such as
``printf()`` (:ref:`section 4.10 <sec-varargs>`).

.. _sec-types:

4.3 Conversions
---------------

.. list-table:: Arguments and results
   :header-rows: 1

   * - C type
     - Unicon argument
     - Unicon result
   * - integer types, ``enum``
     - an integer, or a value convertible to one; error 101 if it is not, or if it is out of range for the type
     - an integer, or a large integer where required
   * - ``_Bool``
     - 0 or 1; any other value is error 101
     - 0 or 1
   * - ``float``, ``double``
     - a real, or a value convertible to one; error 102 if it is not, or, for ``float``, if it is finite and exceeds the range of ``float``. Infinities and NaNs pass unchanged
     - a real
   * - ``char *``
     - a string, or a value convertible to one (error 103); C receives a NUL-terminated copy. ``&null`` passes NULL
     - a string, copied up to the first NUL byte. A NULL result fails
   * - ``T *``, ``T[]`` for a numeric type ``T``
     - a list or an array, passed in place or copied (:ref:`section 5.3 <sec-arrayargs>`); any other value is error 108. ``&null`` passes NULL
     - not allowed: the prototype is error 205 (:ref:`section 11 <sec-limits>`)
   * - ``struct`` *name*, ``struct`` *name* ``*`` with a layout
     - a record (:ref:`section 4.11 <sec-structs>`); any other value is error 107. ``&null`` passes zeros, or NULL for a pointer
     - a new record. A NULL result fails
   * - a pointer to a function
     - a procedure, which C may call for the duration of the call (:ref:`section 4.12 <sec-callbacks>`), or an external value; any other value is error 106. ``&null`` passes NULL
     - not allowed: the prototype is error 205
   * - other pointers
     - an external value of the same pointer type; any other value is error 123. ``&null`` passes NULL
     - an external value. A NULL result fails
   * - ``void``
     - not supported
     - ``&null``

Range checks are exact. An ``unsigned char`` accepts 0 to 255, an
``int32_t`` accepts -2147483648 to 2147483647, and a ``uint64_t``
accepts 0 to 18446744073709551615, returned as a large integer
where necessary. A ``char`` parameter is an integer, not a
one-character string.

Integer and real arguments follow the conversion rules of
built-in functions: the string ``"40"`` converts to 40, and a
real passed for an ``int`` loses its fraction, as with
``integer()``: 1.5 converts to 1 and -1.5 to -1.

A procedure returned by ``loadfunc()`` accepts any number of
arguments. A missing argument is ``&null``, which passes NULL for
a string, an array or a pointer and is an error for a number.
Surplus arguments are ignored.

The procedure produces at most one result. Failure, as for a
NULL string, allows the program to continue with an alternative,
as the ``getenv()`` call in the first example does.

.. _sec-pointers:

4.4 Pointers
------------

A pointer other than a string or a numeric array is represented
as an external value. It holds the address and the name of the
pointed-to type, taken from the prototype: ``FILE`` for
``FILE *``, ``struct tm`` for ``struct tm *``, ``char *`` for
``char **``. Qualifiers are not part of the name. A pointer to a
struct whose layout is specified in the prototype is a record
instead (:ref:`section 4.11 <sec-structs>`).

A pointer argument must be an external value whose type name
matches the parameter. ``void *`` is exempt in both directions:
a ``void *`` parameter accepts any pointer, and a pointer
returned as ``void *`` is accepted by any pointer parameter.

.. literalinclude:: utr31/pointers.icn
   :language: unicon

::

   external external(40)
   written from C
   a NULL result fails
   error 123: invalid type

The final call passes a ``DIR *`` to ``fclose()``, which is
declared to take a ``FILE *``; the call is rejected before C is
entered.

Type names are compared textually. Unicon does not resolve
typedef equivalences; a program that must pass one type as
another declares the parameter ``void *``.

Two external values holding the same address remain distinct
values: ``===`` does not compare addresses.

The pointed-to memory is managed by C. Unicon does not release it
when the external value is collected; the program calls the
library's own release function, as the example does with
``fclose()``.

.. _sec-errors:

4.5 Errors
----------

An unusable prototype raises run-time error 205. ``&errortext``
and the offending value both describe the defect. An argument of
the wrong type, or out of range, raises the same error that a
built-in function raises.

.. literalinclude:: utr31/errors.icn
   :language: unicon

::

   error 205: a parameter must come before ... (in int printf(...))
   error 205: a struct passed by value needs its layout: struct tm (in struct tm localtime(const time_t *t))
   error 205: long double is not supported (in long double sqrtl(long double))
   error 205: ) expected (in int abs(int)
   error 101: integer expected or out of range: 1099511627776

The prototype is checked before the library is opened, so an
invalid prototype is reported whether or not the library exists.

An uncaught error reports the cause in the termination message:

::

   Run-time error 205
   File e1.icn; Line 3
   a parameter must come before ... (in int printf(...))
   offending value: "a parameter must..."

A library that cannot be opened, or a function not found in it,
raises error 216, as in the two-argument form, and a diagnostic
naming both is written to standard error.

.. _sec-libs:

4.6 Library search
------------------

The first argument of ``loadfunc()`` is resolved in the following
order, for both forms:

1. as given, so that the system's loader applies its own search
   path;
2. if it has no directory component, in the directory of the
   running program, where the C of a ``$C`` block is placed;
3. as a bare name;
4. in Unicon's ``plugins/lib`` directories.

A **bare name** has no directory and no suffix: ``"m"``,
``"z"``, ``"sqlite3"``. It denotes a system library, so the same
program loads it on every platform. A bare name may contain
dots, as in ``"glib-2.0"``.

.. list-table:: Resolution of a bare name such as "z"
   :header-rows: 1

   * - Platform
     - Candidates, in order
   * - Linux, BSD
     - ``libz.so``; then the newest ``libz.so.N`` in the directories of ``LD_LIBRARY_PATH``, in the directory of the C library, and in ``/usr/local/lib``, ``/usr/lib64``, ``/lib64``, ``/usr/lib`` and ``/lib``
   * - Haiku
     - as on Linux, with ``LIBRARY_PATH`` and ``/boot/system/non-packaged/lib`` and ``/boot/system/lib``
   * - macOS
     - ``libz.dylib``; then that name or the newest ``libz.N.dylib`` in the directories of ``DYLD_LIBRARY_PATH``, in ``$HOMEBREW_PREFIX/lib``, and in ``/opt/homebrew/lib``, ``/usr/local/lib``, ``/opt/local/lib`` and ``/usr/lib``
   * - Windows
     - ``z.dll``; ``libz.dll``; then the newest ``libz-N.dll``, and then the newest ``zN.dll``, in the directories of ``PATH``; ``"z"`` also matches ``zlib1.dll``, and ``"c"`` and ``"m"`` denote the C runtime used by Unicon, ``ucrtbase.dll`` or ``msvcrt.dll``

Versioned names are significant on Linux. ``libz.so`` belongs to
the development package and is often absent, and ``libc.so`` and
``libm.so`` are linker scripts that cannot be loaded, so ``"c"``
resolves to ``libc.so.6``. Versions are compared numerically,
component by component: 10 is newer than 9.

Haiku provides the C library, the math library and POSIX threads
in a single library, so ``"c"``, ``"m"`` and ``"pthread"`` all
resolve to ``libroot.so``.

Every opened library is cached under the requested name and
reused without a further search. Libraries are never closed.

The three-argument form does not call the library's ``init()``
function, which the two-argument form calls to pass the
run-time system's entry points to the library.

.. _sec-ffibuild:

4.7 Builds with and without libffi
----------------------------------

``configure`` locates libffi through pkg-config or in
Homebrew's directories, and includes the interface when the
library is found. Three options override this:

.. code-block:: sh

   ./configure --disable-ffi          # leave the interface out
   ./configure --enable-ffi           # stop if libffi is missing
   ./configure --with-libffi=DIR      # libffi installed under DIR

A thin build (``--enable-thin``) omits the interface unless
``--enable-ffi`` is given. The ``configure`` summary reports
whether the interface is included.

A program can test for the interface at run time or at
translation time:

.. code-block:: unicon

   if &features == "foreign function interface" then ...

   $ifdef _FFI
   ...
   $endif

In a build without libffi, ``loadfunc()`` with a prototype raises
run-time error 121. All other features described here remain
available: the two-argument ``loadfunc()``, arrays with C element
types, arrays outside the block region, and ``$C`` blocks whose
functions all use the loadfunc convention.

Programs compiled by ``iconc`` link libffi, so the compiler
packages depend on libffi's development files.

.. _sec-errno:

4.8 &errno
----------

After each call through a prototype, ``&errno`` holds the value
the function left in C's ``errno``, or 0 if it set none;
``errno`` is cleared immediately before the call. A call that
fails, for example because of a NULL result, also sets it. In
the interpreter the keyword is per thread; in a program compiled
by ``iconc`` it is shared by all threads, as it is for the
built-in functions that set it. As after a failed system call, a
nonzero value also sets ``&errortext`` to the system's message,
and ``&errornumber`` and ``&errorvalue`` then fail.

.. code-block:: unicon

   strtol := loadfunc("c", "strtol",
                      "long strtol(const char *, void *, int)")
   n := strtol("99999999999999999999", &null, 10)
   e := &errno            # ERANGE: the number is too big for a long
   write(&errortext)      # Numerical result out of range

Every call through a prototype overwrites ``&errno``, so a
program saves it before calling another C function, including
one that only retrieves the value of ``ERANGE`` for comparison.

.. _sec-free:

4.9 Memory allocated by C
-------------------------

A ``char *`` result is copied into a string and the pointer is
discarded. This is correct for a pointer into storage owned by
the library, such as the result of ``getenv()``, and leaks memory
that the caller must free, such as the result of ``strdup()``.
Such a function is declared to return ``void *``, which retains
the pointer as an external value. A one-line C function in a
``$C`` block reads the text, and the library's release function
frees the memory:

.. code-block:: unicon

   procedure main()
      local p
      p := strdup("hello")      # an external value
      write(cstr(p))            # hello
      free(p)
   end

   $C
   "c" { void *strdup(const char *), void free(void *) }
   char *cstr(void *p) { return p; }
   $Cend

``cstr()`` accepts any pointer, since its parameter is
``void *``, and its ``char *`` result is copied up to the first
NUL. After ``free()``, the external value still holds the
address; using it again is undefined, as in C.

In practice the pointer is best confined to one procedure that
returns a Unicon string, as ``getenv()`` does. ``realpath()`` is
such a function: with NULL as its second argument, it returns
the absolute path in memory that the caller must free, or NULL
if the file does not exist. It is defined by POSIX; on Windows,
``_fullpath(NULL, name, 0)`` is equivalent.

.. code-block:: unicon

   procedure main()
      write(full_path("."))                   # /home/me/src
      write(full_path("nowhere") | "no such file")
   end

   # the pointer stays in here: copy the text, free the memory
   procedure full_path(name)
      local p, s
      p := realpath(name, &null) | fail     # a NULL result fails
      s := cstr(p)
      free(p)
      return s
   end

   $C
   #include <stdlib.h>
   "c" { void *realpath(const char *name, char *resolved),
         void free(void *p) }
   char *cstr(void *p) { return p; }
   $Cend

Alternatively, the same operation can be written in C as a
function in the loadfunc convention
(:ref:`section 7.3 <sec-convention>`). It copies the text into a
Unicon string with ``alcstr()``, frees the memory and returns the
string, so the pointer is never visible to the program:

.. code-block:: unicon

   $C
   #include <stdlib.h>
   #include <string.h>
   int full_path(int argc, descriptor argv[])
   {
      char *p, *s;
      word n;
      ArgString(1);
      if ((p = realpath(StringVal(argv[1]), NULL)) == NULL)
         Fail;
      n = strlen(p);
      s = alcstr(p, n);            /* a Unicon string */
      free(p);
      if (s == NULL)
         Error(306);
      RetAlcString(s, n);
   }
   $Cend

The first form expresses all C access through prototypes; the
second performs the operation in a single call.

.. _sec-varargs:

4.10 Variable arguments
-----------------------

A prototype ending with ``...`` accepts any number of arguments
after its declared parameters. Since C provides no type
information for them, each argument's C type is determined by its
value at the call:

.. list-table:: Arguments after the declared parameters
   :header-rows: 1

   * - Unicon value
     - C type
   * - an integer within the range of ``int``
     - ``int``
   * - any other integer
     - ``long long``; error 101 if out of range
   * - a real
     - ``double``
   * - a string
     - ``char *``, a NUL-terminated copy
   * - ``&null`` or an external value
     - a pointer (``&null`` is NULL)

Any other value raises error 123. These are the types produced by
C's default argument promotions, so the callee reads them with
``va_arg(ap, int)``, ``va_arg(ap, long long)``,
``va_arg(ap, double)`` and ``va_arg(ap, char *)``.

.. code-block:: unicon

   printf := loadfunc("c", "printf", "int printf(const char *, ...)")
   printf("%d %lld %.2f %s\n", 3, 2^40, 2.5, "text")

The type is determined by the value, not by the format string:
``printf("%f\n", 1)`` passes an ``int`` where ``printf()`` expects
a ``double``, which is undefined behavior, as in C; ``1.0`` or ``["double", 1]``,
described below, is correct. The string ``"12"`` is passed as a
``char *``, never as a number. Output written by C to ``stdout``
shares its buffer with ``write()``, so ordering is preserved. A
call may pass at most 32 arguments in total; error 205 identifies
the first argument beyond that limit.

When an argument's natural type differs from the type C expects,
a list ``[type, value]`` specifies it. The type is written as in a
prototype, and the value is converted as for a parameter of that
type, with C's default argument promotions applied: a ``float``
is passed as a ``double``, and an integer narrower than ``int``
as an ``int``. A pointer to a numeric type accepts an array or a
list, which C may modify, so ``sscanf()`` is supported:

.. code-block:: unicon

   sscanf := loadfunc("c", "sscanf", "int sscanf(const char *, const char *, ...)")
   n := array(1, 0, "int")
   x := array(1, 0.0, "double")
   sscanf("12 3.5", "%d %lf", ["int *", n], ["double *", x])
   write(n[1], " ", x[1])

writes ``12 3.5``. ``["double", 1]`` passes ``1.0``,
``["long", 5]`` passes a ``long`` for ``%ld`` on every platform,
``["unsigned", 4294967295]`` passes an ``unsigned int`` for
``%u``, and ``["struct tm *", p]`` verifies that the external
value ``p`` is a ``struct tm *``. A type other than a numeric,
string or pointer type, such as a struct, raises error 205, as
does a type that cannot be parsed; a value out of range raises
error 101 or 102. The notation follows Brian Tiffin's ``uniffi``
(:ref:`section 2 <sec-motivation>`), which wrote it ``[value,
TYPE]``; here the type comes first, as in a C cast.

.. _sec-structs:

4.11 Structures
---------------

A C struct maps to a Unicon record. The struct's layout follows
the prototype, separated by ``;``:

.. code-block:: unicon

   record point(x, y)

   procedure main()
      norm := loadfunc("./geo.so", "norm",
                       "double norm(struct point p); " ||
                       "struct point = 16 8 {double x 0 8, double y 8 8}")
      write(norm(point(3, 4)))
   end

writes ``5.0``. The layout gives the struct's size and alignment,
followed by each field's C type, name, offset and size, as
reported by ``sizeof``, ``_Alignof`` and ``offsetof``. A
hand-written layout is valid for a single ABI only; a ``$C``
block derives it from the C header
(:ref:`section 7.5 <sec-structlines>`), which is the recommended
method. A prototype may specify several layouts, each after its
own ``;``.

The record type is the one named after the struct, or after the
name following ``as`` in ``struct point as pt = ...``. Record
fields are matched to struct fields by name:

- A ``&null`` field is passed as 0, or NULL for a pointer, as is
  any struct field the layout omits. Changes made by C to such a
  field are not visible.
- A numeric field accepts the values accepted by a numeric
  parameter of its type (error 101 or 102). A ``char *`` field is
  a string, copied for C and read back up to its first NUL, or
  ``&null`` for NULL. A ``char`` *name* ``[]`` field holds a
  string that must fit with its terminating NUL (error 205
  otherwise). Any other pointer field is an external value; a
  pointer field that C does not modify retains its external
  value.
- A layout cannot describe a nested struct, an array other than a
  ``char`` array, a union or a bit-field.

A parameter declared as a pointer to the struct accepts the
record, which is copied into a C struct for the call and copied
back afterwards unless the parameter is ``const``. It also
accepts an external value of the struct's type, passed unchanged,
and ``&null``, passed as NULL.

A parameter of the struct type itself accepts the record, or
``&null`` for a zero-initialized struct, and is not copied back.
libffi must reproduce the C compiler's layout, so the layout of a
struct passed by value must list every field; an incomplete
layout raises error 205, ``a struct passed by value must list all
its fields``.

A struct result, or a pointer-to-struct result, is a new record;
a NULL result fails. Its type is the program's record of that
name if the record declares every field of the layout, and
otherwise a record type of that name created at run time, which
``type()`` and field references treat identically. A result such
as that of ``localtime()`` is copied into the record immediately.
A pointer that the program must retain, for example to release it
later, is declared without a layout and is then an external
value.

.. _sec-callbacks:

4.12 Pointers to functions
--------------------------

A parameter of pointer-to-function type accepts a Unicon
procedure, which C then calls through the pointer. The following
program sorts with ``qsort()`` from the C library and a Unicon
comparison procedure:

.. code-block:: unicon

   $C
   "c" {
      void qsort(int base[], size_t n, size_t size,
                 int (*cmp)(const int *a, const int *b))
   }
   $Cend

   procedure main()
      L := [31, 4, 15, 9, 26, 5]
      qsort(L, *L, 4, by_last_digit)     # 4 is sizeof(int)
      every writes(!L, " ")
      write()
   end

   # by last digit, then by value
   procedure by_last_digit(a, b)
      return 0 ~= (a % 10 - b % 10) | a - b
   end

writes ``31 4 5 15 26 9``. The parameter is declared as in C,
``T (*name)(params)`` or the equivalent ``T name(params)``; names
are optional. Its result and parameters may use the types of
:ref:`section 4.2 <sec-protos>`, except that it cannot declare
``...`` or another pointer to a function, and cannot return an
array. These raise error 205, as does a function returning a
pointer to a function.

The argument is a procedure, ``&null`` for NULL, or an external
value, passed unchanged. Any other value raises error 106.

On each call from C, C's arguments are converted to Unicon values
as results are (:ref:`section 4.3 <sec-types>`), with two
differences: a pointer to a number is passed as the number it
points to, as for ``qsort()`` above, and a NULL pointer is passed
as ``&null``. A struct passed by pointer is a record; when the
procedure returns, the record's fields are written back to C's
struct unless the parameter is ``const``. A field left ``&null``
retains C's value.

The procedure's result is converted for C as an argument of the
function's result type would be. A string or struct pointer
created for C remains valid until the call that passed the
procedure returns. A procedure for a ``void`` function may fail;
failure of any other procedure ends the call with error 205, ``a
procedure that C called failed:`` followed by the procedure's
name. A result of the wrong type raises error 101, 102, 103, 107
or 123, as for an argument. A run-time error in the procedure
terminates the program or, under ``&error``, is converted to
failure at the point of the error, as elsewhere. After an error,
further calls from C through the pointer return zero immediately,
and the error is raised when C returns.

The pointer is valid only until the call returns, and only on the
calling thread; C must not retain it. A call through the pointer
from another thread returns zero, and the outer call ends with
error 205, ``C called a procedure from another thread:`` followed
by the procedure's name. A build without concurrent threads does
not make this check, and there C must not call through the pointer
from another thread. A procedure called from C may itself
call C with a procedure, to any depth, and ``errno`` is preserved
across the callback.

The thread, which is outside the run-time system for the duration
of the call (:ref:`section 6 <sec-threads>`), re-enters it while
the procedure runs and leaves it again when the procedure returns
to C.

.. _sec-arrays:

5. Arrays
=========

C libraries operate on buffers of numbers. ``array(n, x)`` creates
a list whose elements are stored contiguously as machine words
(for an integer ``x``) or doubles (for a real ``x``). It behaves
as a list, and is converted to an ordinary list when a value of
another type is stored in it or when its size changes. This
section describes how such arrays are shared with C without
copying.

5.1 Arrays created by array()
-----------------------------

An array created by ``array()`` is allocated outside the block
region, regardless of its size. Its storage is obtained from
``malloc()`` and has a fixed address for its whole lifetime. The
collector marks it in place and frees it when it becomes
unreachable (:ref:`section 5.4 <sec-offheap>`).

Arrays created by other means reside in the block region and move
like other blocks: ``list(n, 0)``, ``list(n, 0.0)``,
``list(L)`` of numbers, and the sections, copies and results of
operations on arrays. A program that requires an array to which C
can retain a pointer must create it with ``array()``.

The placement is not observable from Unicon, except that
collections do not copy such arrays. An array created by
``array()`` is still converted to a list when required, unless it
has a C element type, in which case such an operation raises
error 220 (:ref:`section 5.2 <sec-typed>`).

.. _sec-typed:

5.2 Arrays with a C element type
--------------------------------

``array(n, x, ctype)`` creates an array of ``n`` elements with
initial value ``x``, each stored as the C numeric type named by
the string ``ctype``: ``"uint8_t"``, ``"int16_t"``,
``"unsigned short"``, ``"float"``, ``"double"``, or any other
integer or floating type accepted in a prototype. A non-numeric
type raises error 205.

.. literalinclude:: utr31/typed.icn
   :language: unicon

::

    250 7 250 250   list of 4
   a[1] := 256: error 101, integer expected or out of range
   a[1] := "x": error 101
   put(a, 1): error 220, array in use by C or typed array cannot become a list
   b[1] := -1: error 101
   9 elements in the list
   18446744073709551615
   0.1000000014901161

The semantics are:

- Each element occupies the size of its C type; an array of one
  million ``uint8_t`` elements occupies one megabyte.
- An element reads as an integer or a real. A ``float`` element
  reads as a real with the exact value of the ``float``, as the
  last line shows.
- Every store is checked. A value that is not a number of the
  element type, or is out of range, raises error 101, or 102 for
  ``float`` and ``double``. ``_Bool`` accepts 0 and 1.
- The array is never converted to a list. ``put()``, ``push()``,
  ``get()``, ``pop()``, ``pull()`` and any other operation that
  would change its size or representation raise error 220.
- Sections and ``copy()`` preserve the element type. Operations
  that construct a new list from the elements, such as ``|||``,
  ``repl()`` and ``sort()``, produce ordinary lists.
- The array is allocated outside the block region, regardless of
  its size, and never moves.

The last rule motivates the preceding one: C may retain a pointer
to the elements of such an array, so the elements must keep both
their address and their representation. An array created with an
explicit type is always a typed array, even for ``"double"`` and
``"int64_t"``, whose layout matches a plain array; thus
``array(n, 0.0, "double")`` creates doubles to which C may retain
a pointer.

``type()`` of any array is ``"list"``.

.. _sec-arrayargs:

5.3 Arrays as arguments
-----------------------

A parameter ``T *`` or ``T[]`` of a numeric type accepts a list or
an array. Whether C operates on the Unicon data or on a copy
depends on the argument.

**In place.** For an array made by ``array()``, C receives the
address of the elements themselves when their representation
matches the parameter:

- a plain array of reals for ``double``;
- a plain array of integers for a 64-bit integer type, signed or
  unsigned (on a 64-bit build);
- a typed array for a parameter of the same size and kind: both
  floating, or both integer with the same signedness. ``_Bool``
  matches only ``_Bool``.

Nothing is copied, and C's modifications are visible in the array
when the call returns.

**Copied.** Otherwise the elements are converted, one at a time,
into a temporary C array, each checked as an argument of type
``T``. After the call the C array is converted back into the
original list or array, unless the parameter is ``const``. This
applies to every list, and to arrays whose element type differs
from the parameter's.

.. literalinclude:: utr31/arrays.icn
   :language: unicon

::

   load averages: 3 reals
   0.75 * 2^6
    255 255 255 255 0 0 0 0

The second call shows the idiom for a C function that returns a
number through a pointer: a list or array of one element.

Copying back has four consequences:

- A list's elements become numbers of the C type. The list
  ``[1.5, 2, "3.5"]`` passed for ``double[]`` holds three reals
  after the call.
- A value written by C that is out of range for the element type
  of a typed array raises error 101 or 102 after the call.
- A plain array of integers passed for ``double[]`` or
  ``float[]`` accepts only integral values on return: 2.5 from C
  raises error 101 after the call. An array of reals should be
  passed for a floating-point parameter.
- A list or array passed for two parameters of the same call is
  copied twice, and C sees two distinct arrays.

Unicon knows the length of the array it passes, but C does not,
and C's accesses are not bounds-checked. The program is
responsible for passing the length, as most C functions require.

.. _sec-offheap:

5.4 Arrays outside the block region and the collector
-----------------------------------------------------

Blocks in the block region move when the region is collected.
Array blocks created by ``array()``, and all typed array blocks,
are allocated outside it with ``malloc()``. The list header that
refers to such an array block remains in the block region; only
the element block is outside.

A registry records every array block outside the region. It is
an open-addressing hash table of block addresses, kept at most
half full, together with the lowest and highest registered
addresses, so that most pointers are excluded by two comparisons.

The collector treats a registered block as it treats a block in a
region not being collected: it marks the block in place and
traces the pointers it contains. After marking, the sweep of the
registry frees every unmarked block and clears the marks of the
remainder.

Only references from Unicon keep an array alive. A pointer that C
retains does not: the collector frees an unreachable array even
if C still holds a pointer to its elements, and the memory may
then be reused. A program must therefore keep such an array
reachable for as long as C may use it
(:ref:`section 8.5 <sec-examples>`).

Allocating outside the block region does not fill the region,
so it would never cause a collection by itself. The run-time
system therefore counts the bytes allocated outside the region
since the last collection, and treats them as if they had been
allocated in it: when a new array would raise that count above
the size of the current block region, a collection runs first.
A program that repeatedly creates and discards arrays with
``array()`` thus collects at approximately the same rate as one
that allocates the same arrays in the region.

If ``malloc()`` fails, the program terminates with error 307, as
when the block region cannot be expanded.

.. _sec-threads:

6. Other threads during a call
==============================

In a multithreaded program, a collection waits until every
running thread reaches a safe point. A thread executing a C
function is not at a safe point; if it were counted as running, a
C call lasting one second would delay every thread that needs a
collection by one second.

A call through a prototype therefore removes the thread from the
set of running threads for the duration of the call, as the
run-time system does around its own blocking system calls, and
the other threads continue to run and collect.

.. literalinclude:: utr31/collect.icn
   :language: unicon

::

   collect() waited under 100 ms

This is safe because C holds no reference into the heap while it
runs. Strings are copied to C memory, pointers refer to C memory,
and the result is constructed only after the thread re-enters the
run-time system. Blocks in the block region may move during the
call, so arrays are passed as follows:

- An array created by ``array()`` whose element type matches is
  passed in place and *held* for the duration of the call: it
  cannot be freed or converted to a list. An attempt by another
  thread to convert a held array to a list, for example with
  ``put()``, raises error 220. The hold is released when the call
  returns. If another thread is already converting the array to a
  list when the call begins, C receives the previous array, which
  remains valid until the call ends; C's modifications to it are
  discarded.
- An array created by ``list()`` with a matching element type is
  copied, and copied back after the call.
- Lists, and arrays of another element type, are copied as
  usual.
- A record passed for a struct parameter is copied into a C
  struct and copied back after the call
  (:ref:`section 4.11 <sec-structs>`).

Data passed to C in quantity should therefore be created with
``array()``.

Leaving and re-entering the run-time system is inexpensive: two
million calls to ``abs()`` take the same time either way.

A function in the loadfunc convention (:ref:`section 7.3
<sec-convention>`) operates on Unicon values directly, so its
thread remains in the run-time system. During a long operation
that uses no Unicon value, such as waiting on a device, it may
leave the run-time system with two ``icall.h`` macros:

.. code-block:: c

   int send_out(int argc, descriptor argv[])
   {
      long n;
      char *buf;
      ArgString(1);
      n = StringLen(argv[1]);
      if ((buf = malloc(n)) == NULL)
         Error(305);
      memcpy(buf, StringAddr(argv[1]), n);  /* the bytes, not a pointer */
      LeaveRuntime();
      send_to_device(buf, n);   /* no Unicon values in here */
      EnterRuntime();
      free(buf);
      RetArg(1);                /* argv[1] is where the string is now */
   }

Between the two macros, the function must not use any descriptor,
string or block, or call any ``icall.h`` facility, since a
collection may move or free them. This includes a ``char *``
obtained from ``StringAddr()`` or ``StringVal()``, which points
into the string region; the function therefore copies the bytes.
After ``EnterRuntime()`` it reloads its arguments from ``argv``,
which the collector keeps current.

A nested ``LeaveRuntime()`` has no effect, and a function that
returns without ``EnterRuntime()``, for example through ``Fail``
or ``Error()``, re-enters the run-time system on return. In a
function bound through a C prototype the thread is already
outside the run-time system, so both macros have no effect.

.. _sec-cblocks:

7. $C blocks and inline C
=========================

A ``$C`` ... ``$Cend`` block appears at the level of a program's
declarations. It contains two kinds of content, in any order:
declarations of library functions, and C source.

.. literalinclude:: utr31/inline.icn
   :language: unicon

::

   3.0 5.0
   4
    0 1 4 9 16 25
   3

.. _sec-declare:

7.1 Declaring library functions
-------------------------------

A line of the form

::

   library { prototype, prototype as name, ... }

declares functions in a shared library. Each becomes a Unicon
procedure named after the function, or after the name following
``as``. ``as`` serves C names that would shadow a Unicon function
or that are Unicon reserved words. The braces may span several
lines.

``getenv()`` and ``abs()`` are Unicon functions, and ``link`` is
a reserved word, so a program that requires the C library's
versions binds them under other names, or binds them with
``loadfunc()`` to local variables, which hide the built-in
functions within the procedure, as in the first example of
:ref:`section 4 <sec-use>`:

.. code-block:: unicon

   procedure main()
      write(getenv("HOME"))      # Unicon's getenv()
      write(cgetenv("HOME"))     # the C library's
      write(cabs(-7))            # 7
      hardlink("notes.txt", "notes-link.txt") = 0 |
         stop("cannot link notes.txt")
   end

   $C
   "c" {
      char *getenv(const char *name) as cgetenv,
      int abs(int n) as cabs,
      int link(const char *old, const char *new) as hardlink
   }
   $Cend

Without ``as``, the declaration of ``abs`` shadows Unicon's
``abs()`` throughout the program, without a warning:

.. code-block:: unicon

   procedure main()
      write(abs(-2.5))           # 2, not 2.5: C's abs() takes an int
   end

   $C
   "c" { int abs(int n) }
   $Cend

A reserved word without ``as`` is rejected at translation time.
``"c" { int link(const char *old, const char *new) }`` produces

::

   File links.icn; Line 4 # $C: the C function link has the name of a Unicon reserved word; give it another with "as name"

A library name containing a directory or a suffix is written
unquoted: ``./mylib.so { ... }``. A bare name is quoted:
``"m" { ... }``. Any name may be quoted.

The preprocessor does not interpret the prototypes. It extracts
the function name from each and emits a procedure that calls
``loadfunc()`` with the library, the name and the prototype text.
The declaration of ``dist`` in the example expands to the
following procedure, shown here on several lines:

.. code-block:: unicon

   invocable "dist"
   procedure dist(__a[]); static __f; local __t;
      initial { __t := 1
         __f := loadfunc("m", "hypot", "double hypot(double x, double y)") }
      if /__t then
         /__f := loadfunc("m", "hypot", "double hypot(double x, double y)")
      if *__a = 1 & __a[1] === dist then return \__f
      return (\__f | fail) ! __a; end

The library is therefore opened at the first call, not at program
start. A program that never calls the function never requires the
library, and an invalid prototype is reported as a run-time error
at the first call. The ``initial`` clause ensures that threads
calling the function concurrently for the first time wait for a
single load. Under error conversion the call fails, and each
subsequent call retries the load and reports the error again.

The procedure is invocable, so ``proc()`` finds it by name and the
linker keeps it even when no call in the program names it. Called
with itself as its only argument, it produces the bound C function
instead of calling it; the runtime uses this to call C functions
directly, as for random engines written in C (UTR 32).

.. _sec-csource:

7.2 C functions in the source
-----------------------------

Everything in a block that is not a library declaration is C.
Each function defined there that is not ``static`` becomes a
procedure, bound through its own declaration. ``static``
functions, variables, types, and ``#include`` and ``#define``
lines are visible only to C. A function defined in more than one
branch of ``#if`` is bound once when its parameters are the same
in each branch; otherwise the translator reports it.

Parameters and results follow :ref:`section 4.3 <sec-types>`,
because the binding is an ordinary ``loadfunc()`` call with the
function's declaration as the prototype. A function whose
declaration the prototype parser does not accept, such as one
with a ``union`` parameter passed by value, compiles, but its
first call from Unicon raises error 205. Such a function should
be declared ``static`` if it is used only from C.

The C code sees only the headers it includes. The types of
``<stdint.h>`` are known to the prototype parser but not to the C
compiler unless the C includes that header. All the C of one
source file is compiled as one unit, in source order
(:ref:`section 7.6 <sec-howbuilt>`), so a header included in one
block is visible in the blocks that follow it.

``#include "file"`` searches the directory of the Unicon source
file.

A C function named after a Unicon reserved word, such as ``next``
or ``end``, cannot become a procedure, and the translator reports
an error. Such a function can be declared ``static`` and called
from another function, or, for a library function, bound under another
name with ``as`` (:ref:`section 7.1 <sec-declare>`). The block

.. code-block:: unicon

   $C
   int next(int n) { return n + 1; }
   $Cend

is rejected with

::

   File count.icn; Line 2 # $C: the C function next has the name of a Unicon reserved word; make it static and call it from another

whereas the following is accepted, and ``next_of(41)`` returns 42
in Unicon:

.. code-block:: unicon

   $C
   static int next(int n) { return n + 1; }
   int next_of(int n) { return next(n); }
   $Cend

Because the directives are processed by the preprocessor, and
expanding a block into procedures involves no compilation, tools
that only preprocess a program, including the language server,
see the generated procedures.

.. _sec-convention:

7.3 The loadfunc convention
---------------------------

A function defined as

.. code-block:: c

   int f(int argc, descriptor argv[])

(or with ``descriptor *argv`` or ``dptr argv``) is bound with the
two-argument ``loadfunc()``. It receives Unicon descriptors and
uses the macros of ``icall.h``, which the translator includes
ahead of the file's C when any function requires it. ``count()``
in the example above is such a function.

This convention covers what the prototype layer cannot express: a
function that takes a variable number of arguments, takes or
returns a list, fails, or raises a Unicon run-time error.
``icall.h`` is installed with Unicon, and its ``IListVal`` and
``RListVal`` macros accept typed arrays as well as lists and plain
arrays. Its ``LeaveRuntime()`` and ``EnterRuntime()`` macros allow
other threads to collect during a long wait (:ref:`section 6
<sec-threads>`).

.. _sec-cfiles:

7.4 C files in $include
-----------------------

``$include`` determines the language from the file name's
extension: a file ending in ``.c`` or ``.h`` is C. No new
directive is required, and the file's content is not inspected
to determine its language.

``$include "file.c"`` reads a C file as if its text appeared in a
``$C`` block at that line: each non-``static`` function becomes a
procedure, and the file is compiled with the program's other C.

``$include "file.h"`` defines the header's constants. Each
``#define`` whose value is a single literal (an integer in any C
base, a real, a string or a character) or a previously defined
constant, and each ``enum`` member, becomes a symbol as if by
``$define``. A character constant becomes its code. A name
already defined by the program keeps the program's value, so a
program can override a header's constants. A later ``#define`` of
a name replaces the earlier one, ``#undef`` removes it, and a name
that is a Unicon reserved word is skipped. Only the named header
is read, not the headers it includes, and conditional sections
under ``#if``, ``#ifdef`` or ``#ifndef`` are skipped, except the
header's include guard, because the translator cannot determine
which branch the C compiler would take. Expressions such as
``(A + 1)``, casts and function-like macros are also skipped, as
is an enum member whose value is one of these, together with the
following members up to the next one with a literal value. A
system header such as ``<sys/types.h>`` defines most of its
contents in the headers it includes and under conditions, so
``$include`` of it yields few symbols; C code obtains its types
with ``#include`` in a ``$C`` block.

When a ``.c`` file of the same name accompanies the header, the
header is treated as the interface of a C module: each function
prototype in it becomes a procedure, and the ``.c`` file is
compiled into the program's library. Functions of the ``.c`` file
not declared in the header are not bound. A header without a
corresponding ``.c`` file yields only its constants, so a
library's installed header can be read for them. The header is
searched for in the directory of the source file, then in the
``$include`` search path, then in ``CPATH``, ``C_INCLUDE_PATH``
and the standard include directories.

.. literalinclude:: utr31/stats.h
   :language: c

.. literalinclude:: utr31/cinclude.icn
   :language: unicon

::

   2.666666666666667
    12.5 37.5 50.0 (at most 1024 values)

``mean()`` declares its array parameter ``const``, so the list is
not copied back; ``normalize()`` does not, so the list receives
C's values.

A ``.c`` file is searched for in the directory of the source
file, then in the ``$include`` search path. In a header,
``extern``, ``inline``, ``__attribute__((...))`` and
``extern "C"``, before a prototype or as a guard, are ignored, and
a pointer to a function,
or a function that returns one, is not bound.

.. _sec-structlines:

7.5 Struct lines
----------------

A line by itself in a ``$C`` block such as

::

   struct tm (tm_year, tm_mon, tm_mday) as date

declares the record ``date(tm_year, tm_mon, tm_mday)`` for
``struct tm`` (without ``as``, a record named ``tm``), and
supplies its layout to every function in the source file that
follows the line and takes or returns the struct or a pointer to
it. The line is not C and is not passed to the C compiler.

.. literalinclude:: utr31/structs.icn
   :language: unicon

::

   1798191000
   weekday 5, day 359 of the year
   2027-1-1

``timegm()`` normalizes the struct and fills in the weekday and
the day of the year, which the record receives because the
parameter is a pointer. ``gmtime_r()`` returns the pointer it was
given, so its result is a second record with the same fields.
``time_t *`` is a pointer to a number, so it accepts a list.

For each struct line the translator adds a small C function to
the program's library. It reports ``sizeof`` and ``_Alignof`` of
the struct and, for each field, ``offsetof``, ``sizeof`` and a
type code, which C11's ``_Generic`` selects from the numeric
types, ``char *``, ``void *`` and ``char`` arrays. The struct must
be defined in the block or in a header that the block includes.
A field of any other type raises error 205, ``field type not
supported``, at the first call of a function that uses the
struct, and a bit-field causes a compilation error.

A struct line must precede the functions that use it, including
the prototypes of a header named by ``$include``. A record name
that coincides with the name of a bound function, as with
``struct stat`` and ``stat()``, requires ``as``. In the following
example both are renamed, the record because Unicon has its own
``stat()``, and the C function because the record would otherwise
take its name:

.. code-block:: unicon

   procedure main()
      local st
      st := statinfo()
      if cstat("notes.txt", st) = 0 then
         write("notes.txt has ", st.st_size, " bytes")
      write(stat("notes.txt").size)      # Unicon's stat(), the same
   end

   $C
   #include <sys/stat.h>
   struct stat (st_size, st_mode) as statinfo
   "c" { int stat(const char *path, struct stat *buf) as cstat }
   $Cend

Without the first ``as``, the record ``stat`` and the procedure
``stat`` share a name, and the translator reports ``"stat":
inconsistent redeclaration``. With only ``as cstat``, the record
``stat`` shadows Unicon's ``stat()``, and ``stat("notes.txt")``
constructs a record instead of returning the file's status.

.. _sec-howbuilt:

7.6 Building the C code
-----------------------

All C code of one Unicon source file is linked into one shared
library named after the file: ``prog.icn`` yields ``prog-c.so``,
or ``prog-c.dll`` on Windows. The translator builds it after
preprocessing the file, whether it produces an executable or
only a ``.u`` file with ``-c``. The library is placed in the
program's directory: the current directory, or the directory of
the ``-o`` argument.

The C compiler is the one named by the environment variable
``CC``, or otherwise the compiler that built Unicon, as recorded
in ``&features``. For the example above, on Linux, the command is
as follows, with the ``icall.h`` directory abbreviated:

.. code-block:: sh

   gcc -shared -O2 -fPIC -o inline-c.so /tmp/uni11844798.c -lm \
       -I. -I.../uni/icall

The temporary file contains the C code of the file's blocks, each
preceded by a ``#line`` directive, so the C compiler reports
errors at lines of the Unicon source. Here line 7 of ``bad.icn``
belongs to a ``$C`` block (gcc output, abridged):

::

   bad.icn: In function 'twice':
   bad.icn:7:15: error: 'm' undeclared (first use in this function)
       7 |    return 2 * m;
         |               ^
   bad.icn: the C in $C did not compile

Translation stops if the C code does not compile.

**Libraries.** The C code is linked against every library that the
file's ``$C`` blocks name by a bare name. An empty declaration
suffices: ``"z" {}`` makes zlib available to the C code and adds
``-lz`` to the command. The library's development files must be
installed, since the linker requires the header and the
unversioned ``libz.so``. The math library is always linked.

**Undefined functions.** On Linux, FreeBSD, NetBSD and DragonFly
the library is linked with ``-Wl,-z,defs``, so a C function that
is called but not defined anywhere is reported as a link error at
translation time rather than as a failure at the first call. The
option is omitted when the C code uses the run-time system (a
function in the loadfunc convention, or a ``.c`` or ``.o`` file
named in a declaration), because ``iconx`` provides those symbols
when the library is loaded. On macOS such code is linked with
``-undefined dynamic_lookup`` for the same reason, and the
``include`` and ``lib`` directories of Homebrew and MacPorts are
searched.

**Object and C files.** A declaration may name a ``.c`` or ``.o``
file in place of a library, as in the original ``$C``:
``vsum.o { double vec1_sum(const double[], int) }``. The file is
compiled or linked into the program's library, and the function
is bound by its prototype. A relative name is resolved in the
directory of the source file, or else in the current directory,
where an out-of-tree build places its object files.

**At run time** the program loads ``prog-c.so`` from the
directory that holds the program file, also when the program is
started through ``PATH`` or a symbolic link
(:ref:`section 4.6 <sec-libs>`). The program and its
library are installed together.

The library is rebuilt on every translation of the file. The same
library serves both the interpreter and ``iconc``.

.. _sec-cplusplus:

7.7 C++
-------

C++ code is reached through functions with C linkage. In a
``$C`` block compiled as C++, a definition marked ``extern "C"``,
by itself or inside an ``extern "C" { ... }`` block, is bound like
a C function, and its body can use the whole C++ language and
library. When the code contains ``extern "C"``, only functions
with C linkage are bound; a function without it has a C++ symbol
name that the program cannot load, and the bound functions can
call it. The block is compiled as C++ when ``CC`` names the
C++ compiler:

.. code-block:: sh

   CC=g++ unicon words.icn

All the C code of the file is then compiled as C++. Classes,
overloaded functions, templates and methods are not bound
directly; a function with C linkage wraps each use and passes an
object as a ``void *``:

.. code-block:: unicon

   procedure main()
      c := counter_new()
      every counter_add(c, !["to", "be", "or", "not", "to", "be"])
      write(counter_get(c, "be"), " ", counter_size(c))   # 2 4
      counter_free(c)
   end

   $C
   #include <map>
   #include <string>

   typedef std::map<std::string, int> counter;

   extern "C" {
   void *counter_new(void) { return new counter; }
   void counter_add(void *c, const char *w) { (*(counter *)c)[w]++; }
   int counter_size(void *c) { return (int)((counter *)c)->size(); }
   void counter_free(void *c) { delete (counter *)c; }
   }

   extern "C" int counter_get(void *c, const char *w)
   {
      counter::const_iterator i = ((counter *)c)->find(w);
      return i == ((counter *)c)->end() ? 0 : i->second;
   }
   $Cend

An exception must not leave a function with C linkage: such a
function catches it and returns a value that reports the error,
or, in the loadfunc convention, fails or returns an error number.
``icall.h`` declares the functions of the run-time system with C
linkage, so the loadfunc convention is available from C++ as
from C. A C++ library that exports C functions, usually through a
header with ``extern "C"`` guards, is declared, loaded or named in
``$include`` like a C library and needs no C++ compiler.
Struct lines (:ref:`section 7.5 <sec-structlines>`) are not
available in C++ code, because the code generated for them uses
C11's ``_Generic``.

.. _sec-otherlangs:

7.8 Other languages
-------------------

Any language that builds a shared library of functions with the C
calling convention is reached the same way: the program loads the
library with ``loadfunc()`` or declares it in a ``$C`` block, with
the prototype of each function in C terms.
Go marks such functions with ``//export`` and builds the library
with ``-buildmode=c-shared``:

.. code-block:: go

   package main

   // #include <stdint.h>
   import "C"

   import (
      "crypto/sha256"
      "encoding/hex"
      "unsafe"
   )

   //export Sha256Hex
   func Sha256Hex(s *C.char) *C.char {
      sum := sha256.Sum256([]byte(C.GoString(s)))
      return C.CString(hex.EncodeToString(sum[:]))
   }

   //export SumInts
   func SumInts(a *C.int64_t, n C.int) C.int64_t {
      var t C.int64_t
      for _, x := range unsafe.Slice(a, int(n)) {
         t += x
      }
      return t
   }

   func main() {}

.. code-block:: sh

   go build -buildmode=c-shared -o libgohash.so hash.go

The string that ``Sha256Hex()`` returns is allocated with C's
``malloc()``, so the program frees it as in
:ref:`section 4.9 <sec-free>`, and a typed array is passed to Go in
place:

.. code-block:: unicon

   procedure main()
      sha := loadfunc("./libgohash.so", "Sha256Hex", "void *Sha256Hex(char *s)")
      sum := loadfunc("./libgohash.so", "SumInts",
                      "int64_t SumInts(const int64_t a[], int n)")
      free := loadfunc("c", "free", "void free(void *p)")

      p := sha("abc")
      write(cstr(p))                 # ba7816bf...
      free(p)

      A := array(4, 0, "int64_t")
      every i := 1 to 4 do A[i] := 10 * i
      write(sum(A, *A))              # 100
   end

   $C
   char *cstr(void *p) { return p; }
   $Cend

Rust marks such functions ``#[no_mangle] pub extern "C"`` and
builds a ``cdylib``:

.. code-block:: rust

   #[no_mangle]
   pub extern "C" fn gcd(mut a: u64, mut b: u64) -> u64 {
       while b != 0 {
           let t = a % b;
           a = b;
           b = t;
       }
       a
   }

   #[no_mangle]
   pub extern "C" fn scale(a: *mut f64, n: i32, k: f64) {
       let v = unsafe { std::slice::from_raw_parts_mut(a, n as usize) };
       for x in v.iter_mut() {
           *x *= k;
       }
   }

.. code-block:: sh

   rustc --crate-type cdylib -O -o libgcd.so lib.rs

.. code-block:: unicon

   procedure main()
      gcd := loadfunc("./libgcd.so", "gcd", "uint64_t gcd(uint64_t a, uint64_t b)")
      scale := loadfunc("./libgcd.so", "scale", "void scale(double a[], int n, double k)")
      write(gcd(84, 36))             # 12
      L := [1.0, 2.5, 4.0]
      scale(L, *L, 2.0)
      every writes(!L, " ")          # 2.0 5.0 8.0
      write()
   end

The rules for C apply to these functions as well. A pointer into a
Unicon value is valid only during the call. Memory that the
library allocates is freed by the library's own function, or by
``free()`` where the library allocates it with ``malloc()``, as Go's
``C.CString()`` does. A language with its own run-time system, such
as Go, starts it when the library is loaded and keeps its own
threads beside the program's.

7.9 Translator diagnostics
--------------------------

.. list-table:: Diagnostics for $C and C files
   :header-rows: 1

   * - Message
     - Cause
   * - ``$C: unfinished C code block``
     - missing ``$Cend``
   * - ``$C: missing } after "lib"``
     - an unterminated declaration
   * - ``$C: expected a C prototype: ...``
     - an entry of a declaration that is not a prototype
   * - ``$C: expected "as name" after ...``
     - text after a prototype other than ``as`` and a name
   * - ``$C: the C function next has the name of a Unicon reserved word; ...``
     - a function that cannot become a procedure under its own name
   * - ``$C: the field next has the name of a Unicon reserved word``
     - a struct line listing a field that a record cannot have
   * - ``$C: the record end has the name of a Unicon reserved word; ...``
     - a struct line whose record requires ``as``
   * - ``$C: struct s lists a twice``
     - a field listed twice in a struct line
   * - ``$C: a second struct line for struct s``
     - two struct lines for the same struct in one source file
   * - ``$include: cannot open "file"``
     - the file cannot be found
   * - ``$include: no function prototypes or constants in "file.h"``
     - a header with a corresponding C file but nothing to bind or define
   * - ``$include: no constants in "file.h" and no "file.c" beside it``
     - a header that yields nothing
   * - ``file: the C in $C did not compile``
     - the C compiler or linker reported an error

.. _sec-tips:

7.10 Useful tips
----------------

**The C preprocessor does not reach a declaration.** A
declaration such as ``"c" { ... }`` is read by the translator and
passed to ``loadfunc()`` as text. A name defined by ``#define``,
in the block or in a header, is not expanded in it, and neither is
one defined by ``$define``. A type that a header defines, such as
``clockid_t``, is unknown to it. Error 205, ``unknown type``, is the
usual symptom; the declaration must give the underlying type, here
``int``.

**A constant from a system header needs a C function.**
``$include`` of a header reads only that file, and skips
conditional sections and computed values
(:ref:`section 7.4 <sec-cfiles>`). The C compiler sees every
definition, so a function in the block can return the value:

.. code-block:: unicon

   $C
   #include <time.h>
   int clock_monotonic(void) { return CLOCK_MONOTONIC; }
   $Cend

**Conditional compilation.** ``#ifdef`` and the other C
conditionals inside a block apply to C code only. Every
declaration in the block is bound, whichever branch it stands in.
``$ifdef`` is not recognized inside a block. To select
declarations, place ``$ifdef`` around whole blocks:

.. code-block:: unicon

   $ifdef _MS_WINDOWS
   $C
   "ucrtbase" { int _getpid(void) as processid }
   $Cend
   $else
   $C
   "c" { int getpid(void) as processid }
   $Cend
   $endif

**A C header can rename a function.** A declaration binds the
symbol with exactly the name it gives. A header may direct
compiled C to a different symbol, by a macro or by an assembler
name attached to the prototype. In the GNU C library on 32-bit
systems, functions whose arguments involve ``time_t`` or ``off_t``
exist in two versions. When C is compiled with a 64-bit
``time_t``, a call of ``clock_getres()`` refers to
``__clock_getres64()``, whereas a declaration of
``clock_getres`` binds the version with a 32-bit ``time_t``. A
struct line takes its layout from the header, so it describes the
64-bit version, and the fields hold wrong values after the call.
``stat()``, ``time()`` and ``select()`` are affected in the same
way.

The following function returns 1 when the compiled name and the
symbol are the same function, and 0 when the header has renamed it:

.. code-block:: unicon

   procedure main()
      if same_getres() = 0 then
         write("time.h renames clock_getres()")
   end

   $C
   #define _GNU_SOURCE
   #include <dlfcn.h>
   #include <time.h>
   int same_getres(void)
   {
      return (void *)clock_getres == dlsym(RTLD_DEFAULT, "clock_getres");
   }
   $Cend

When they differ, a C function in the block that calls the library
function avoids the problem, because the compiler then chooses both
the function and the layout. This is the safer form for any
function that takes a struct containing a time or a file offset.

.. _sec-examples:

8. Worked examples
==================

The distribution includes nine example programs in
``uni/cint``: one for each mode of use, one for the Raspberry Pi
and two random engines. ``make`` builds them and ``make run`` runs
all but the Raspberry Pi example.
The excerpts below show the relevant parts of each; some long
lines are wrapped.

8.1 sysinfo: C library calls, nothing compiled
----------------------------------------------

Four C library functions are bound by prototype. The host name
is returned in a buffer filled by C, an array of ``char``; the
load averages are returned in an array of doubles passed in
place.

.. code-block:: unicon

   gethostname := loadfunc("c", "gethostname",
                           "int gethostname(char name[], size_t len)")
   getloadavg := loadfunc("c", "getloadavg",
                          "int getloadavg(double avg[], int n)")
   ...
   buf := array(256, 0, "char")           # C writes the name into it
   gethostname(buf, *buf) = 0 | stop("gethostname failed")
   name := ""
   every i := 1 to *buf do name ||:= char(0 ~= buf[i]) | break

   load := array(3, 0.0)                  # an array of doubles goes in place
   if getloadavg(load, 3) = 3 then
      write("load      ", load[1], " ", load[2], " ", load[3])

``char name[]`` declares an array of bytes; ``char *name`` would
declare a string, which C cannot modify.

::

   pid       885
   host      vm
   load      0.03564453125 0.0283203125 0.00244140625
   errno 1   Operation not permitted
   errno 2   No such file or directory
   errno 3   No such process

8.2 zcrc: zlib through declarations
-----------------------------------

A ``$C`` block declares five zlib :cite:`zlib` functions; nothing
is compiled. Strings supply the input bytes. The output buffer is
an array of ``unsigned char``, and the length that ``compress2()``
reads and updates through a pointer is a one-element array of
``unsigned long``.

.. code-block:: unicon

   $C
   "z" {
      char *zlibVersion(void),
      unsigned long crc32(unsigned long crc, const char *buf, unsigned len),
      unsigned long compressBound(unsigned long n),
      int compress2(unsigned char dest[], unsigned long destlen[],
                    const char *src, unsigned long n, int level) as zcompress,
      ...
   }
   $Cend
   ...
   s := repl("Unicon calls C. ", 4096)
   dest := array(compressBound(*s), 0, "unsigned char")
   dlen := array(1, *dest, "unsigned long")      # in: room, out: bytes used
   zcompress(dest, dlen, s, *s, 9) = 0 | stop("compress failed")
   write(*s, " bytes compress to ", dlen[1])

::

   zlib 1.3
   cbd591e7  zcrc.icn
   65536 bytes compress to 171
   round trip ok

8.3 sqlmini: SQLite without a line of C
---------------------------------------

SQLite :cite:`SQLite` returns its handles through pointer
parameters: ``sqlite3_open(const char *, sqlite3 **)``. A
prototype cannot express a pointer output parameter
(:ref:`section 11 <sec-limits>`), so the program declares the
handle as a pointer-sized integer and receives it in a
one-element ``intptr_t`` array:

.. code-block:: unicon

   $C
   "sqlite3" {
      char *sqlite3_libversion(void),
      int sqlite3_open(const char *file, intptr_t db[]),
      int sqlite3_close(intptr_t db),
      char *sqlite3_errmsg(intptr_t db),
      int sqlite3_prepare_v2(intptr_t db, const char *sql, int n,
                             intptr_t stmt[], void *tail),
      int sqlite3_step(intptr_t stmt),
      char *sqlite3_column_text(intptr_t stmt, int col),
      ...
   }
   $Cend
   ...
   h := array(1, 0, "intptr_t")
   sqlite3_open(":memory:", h) = 0 | stop("cannot open database")
   db := h[1]

The program declares these functions in the ``$C`` block rather
than with ``$include`` of ``sqlite3.h``, because a header without
a corresponding ``.c`` file yields only constants
(:ref:`section 7.4 <sec-cfiles>`) and the handles are declared
here as ``intptr_t``.

This approach forgoes type checking: ``db`` is a plain integer.
A two-line C function in the block that calls ``sqlite3_open()``
and returns the ``sqlite3 *`` would preserve it.

``sqlite3_column_text()`` returns NULL for an SQL NULL, so the
call fails and the program substitutes a default:
``left(sqlite3_column_text(st, i) | "NULL", 10)``.

::

   SQLite 3.45.1
   Icon      1977
   Unicon    1999

8.4 zpack: inline C linked against a library
--------------------------------------------

Here the C code in the block calls zlib directly. The ``"z"``
declaration in the same block adds ``-lz`` to the link
command.

.. code-block:: unicon

   $C
   #include <stdlib.h>
   #include <zlib.h>
   "z" {
      const char *zlibVersion(void)
   }

   /* the bytes that s packs to, or -1 */
   long packed_size(const char *s, long n)
   {
      uLongf out = compressBound(n);
      Bytef *buf = malloc(out);
      int rc;
      if (buf == NULL)
         return -1;
      rc = compress(buf, &out, (const Bytef *)s, n);
      free(buf);
      return rc == Z_OK ? (long)out : -1;
   }
   $Cend

::

   zlib 1.3
   7 bytes pack to 15
   16000 bytes pack to 75
   1019 bytes of a file pack to 550

8.5 ringstat: C keeps a pointer
-------------------------------

C retains a pointer to a Unicon array after one call and writes
samples into it on every subsequent call. The array has a C
element type, so it never moves, regardless of intervening
collections.

.. code-block:: unicon

   $C
   #include <math.h>
   static double *ring;
   static int size, at;

   void ring_attach(double buf[], int n) { ring = buf; size = n; at = 0; }

   /* store n samples of a slow sine wave plus a ramp */
   void ring_feed(int n)
   {
      static long tick;
      for (; n > 0; n--, tick++) {
         ring[at] = sin(tick * 0.05) + tick * 0.001;
         at = (at + 1) % size;
         }
   }
   $Cend

   procedure main()
      local buf, i, sum, hi
      buf := array(64, 0.0, "double")     # stays where it is, always
      ring_attach(buf, *buf)
      every i := 1 to 5 do {
         ring_feed(200)
         every 1 to 2000 do list(50)      # make garbage: collections happen
         collect()
         ...

::

   round 1: mean 0.709 max 1.157
   round 2: mean 0.082 max 1.29
   round 3: mean 0.505 max 1.531
   round 4: mean 1.158 max 1.786
   round 5: mean 0.374 max 1.254

If the array were created with ``list(64, 0.0)`` instead, a
collection could move the 64 doubles and leave C writing to
stale memory. The program must also keep ``buf`` reachable for
as long as C uses it: the collector frees an array that is
unreachable from Unicon, regardless of pointers held by C.

The same pattern applies to audio buffers and vertex arrays.

8.6 mandel: a C function on several threads
-------------------------------------------

The inner loop is written in C; threads, rows and output are
handled in Unicon. Each thread computes every fourth row. A
thread executing C does not delay a collection in the others.

.. code-block:: unicon

   # rows k, k+n, k+2n, ... : each thread stores into its own slots of rows
   procedure band(k, n, w, h)
      local y, row
      every y := k to h - 1 by n do {
         row := array(w, 0, "unsigned char")
         mandel_row(row, w, -2.2, 3.2 / w, -1.2 + 2.4 * y / (h - 1), 60)
         rows[y + 1] := row
         }
   end

Each row is a typed array outside the block region, so C fills
it in place while other threads collect. ``./mandel 56 15 4``
prints:

::

                                      ....
                                    ...#@.:
                               .......@@@:.... ..
                             ...:@@@@@@@@@@@@@@@.
                   ..........@@@@@@@@@@@@@@@@@@@@+
                 ...@@@@@@@@:@@@@@@@@@@@@@@@@@@@@.
       @@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@+..
                 ...@@@@@@@@:@@@@@@@@@@@@@@@@@@@@.
                   ..........@@@@@@@@@@@@@@@@@@@@+
                             ...:@@@@@@@@@@@@@@@.
                               .......@@@:.... ..
                                    ...#@.:
                                      ....

8.7 gpioblink: GPIO with libgpiod v2
------------------------------------

libgpiod :cite:`libgpiod` controls the GPIO lines of Linux
boards such as the Raspberry Pi through the kernel's character
devices. Version 2 of its interface consists of opaque objects: a
chip, line settings, a line configuration, a line request, and an
edge event buffer. A ``$C`` block declares the functions; nothing
is compiled. Each object is returned as a typed external value, a
NULL result fails, and enumerations are ints. The program defines
the constants it uses with ``$define``, so that it builds where
``gpiod.h`` is not installed; where it is, ``$include "gpiod.h"``
defines all of them (:ref:`section 7.4 <sec-cfiles>`).

.. code-block:: unicon

   $C
   "gpiod" {
      struct gpiod_chip *gpiod_chip_open(const char *path),
      int gpiod_line_config_add_line_settings(struct gpiod_line_config *c,
         const unsigned int offsets[], size_t n,
         struct gpiod_line_settings *s),
      int gpiod_line_request_wait_edge_events(
         struct gpiod_line_request *r, int64_t timeout_ns),
      ...
   }
   $Cend
   ...
   chip := gpiod_chip_open(chipname) | stop(chipname, ": ", strerror(&errno))
   ...
   every 1 to secs * 4 do {
      gpiod_line_request_set_value(req, led, on := 1 - on)
      if gpiod_line_request_wait_edge_events(req, 250000000) > 0 then {
         n := gpiod_line_request_read_edge_events(req, buf, 16)
         every i := 0 to n - 1 do {
            e := gpiod_edge_event_buffer_get_event(buf, i)
            ...

The LED on line 17 blinks at 2 Hz, and the wait for button edges
provides the delay; other threads run during the wait. The line
offsets are passed as a list, converted to an ``unsigned int``
array for the call. When the request fails, the program saves
``&errno`` before releasing the settings, since those calls may
change it.

The prototypes and enumeration values match ``gpiod.h`` of
libgpiod 2 (C API 2.2.1). On a system without a GPIO chip the
program reports the library version and then the failure to open
the chip, with its ``&errno`` text.

8.8 mtengine and rabbitengine: random engines in C
--------------------------------------------------

A random engine written in C is a set of functions named after the
engine. ``open(name, "e?", "provider=custom")`` finds them, and the
handle it returns serves ``?x``, ``reads()`` and ``&random`` like a
built-in engine (UTR 32, section 8). ``mtengine`` implements the
64-bit Mersenne Twister, MT19937-64:

.. code-block:: unicon

   mt := open("mt", "e?", "provider=custom", "seed=5489")
   &random := mt
   &random := 2026
   every 1 to 10 do writes(" ", ?6)
   ...
   $C
   size_t mt_size(void) { return (NN + 1) * sizeof(uint64_t); }
   void mt_seed(uint64_t *s, uint64_t v) { ... }
   uint64_t mt_next(uint64_t *s) { ... }
   $Cend

Its first output for seed 5489 is 14514284786278117030, the
reference value. ``rabbitengine`` implements the Rabbit stream
cipher (RFC 4503). A string of 48 hexadecimal digits sets its key
and IV, 16 digits set a new IV, ``rbt_real`` supplies the reals
for ``?x``, and ``rbt_bytes`` and ``rbt_skip`` serve ``reads()`` and
``seek()`` from whole keystream blocks. Its draws match those of the
rngRbt plugin for the same seed. Both examples need a build with OpenSSL.

.. _sec-impl:

9. Implementation notes
=======================

**The prototype parser.** The parser tokenizes the prototype and
reads a result type, an optional name and the parameters. Each
type is represented by a ``struct uffi_type``: a kind (void,
integer, real, string, array, pointer, struct, struct pointer,
function pointer), a size in bytes, and
flags for unsigned, real, ``const`` and ``_Bool``; a pointer also
carries its type name. A struct with a layout is represented by a
``struct uffi_struct`` that lists each field's name, offset, size
and type, and caches its record constructor once resolved. A
complete prototype is a ``struct uffi_sig``. The same parser reads
the element type of ``array(n, x, ctype)``, so both interpret type
names identically.

``uffi_prep()`` translates the signature into a libffi call
descriptor once, when the function is loaded, and ``uffi_call()``
performs the call. Values cross the boundary between the run-time
system and the libffi layer in a union holding a 64-bit integer, a
double or a pointer; ``uffi_call()`` narrows each argument to its
C width and widens the result. The run-time system does not depend
on libffi's header.

**The procedure.** ``loadfunc()`` builds a standard procedure
block. The block's function slot holds either the address of the
C function or, for a prototype binding, the signature, together
with a flag that distinguishes the two. The glue routine through
which every loaded function is called tests the flag and either
calls the function or passes the signature and the arguments to
``ffi_dispatch()``. Signatures, like procedure blocks, are never
freed.

**The call.** ``ffi_dispatch()`` proceeds in a fixed order,
because no heap allocation may occur between taking the address
of an array's elements and the return of the C function:

1. Convert every argument. Conversion may allocate, so no address
   of heap data is taken yet. Strings are copied to C memory.
   Arrays eligible to be passed in place are only recorded.
2. Re-examine the recorded arrays. Converting a later argument may
   trigger a collection, and another thread may meanwhile have
   converted an array to a list. Such an argument is copied
   instead; copying may itself collect, so the check repeats until
   no change is found.
3. Take the addresses of the arrays passed in place. Hold those
   outside the block region and copy the others.
4. Call the function with the thread outside the run-time system.
5. Release the holds, copy arrays back, and only then construct
   the result.

Another thread may modify a copied array during the call; C's
values are written back into as many elements as the array then
has.

**Pointers.** The external value for a pointer occupies three
words: a tag identifying values created by the interface, the
address, and the address of the type name in the originating
signature.

**Pointers to functions.** For each procedure argument,
``ffi_dispatch()`` creates a libffi closure from the parameter's
signature, prepared when the function was loaded, and passes the
closure's code address. When C invokes it, the closure's entry
point saves ``errno``, passes the C arguments to
``ffi_callback()`` in the run-time system, and stores the result
in the form libffi requires, widening small integers to a full
word. ``ffi_callback()`` verifies the thread, places the arguments
on the tended list, and calls the procedure with
``calliconproc()``, the routine also used to call signal handlers
and pattern procedures. The first error is retained until the end
of the call, and the closures are freed when the call returns.

``calliconproc()`` allocates its instruction buffer on its own
stack, so a callback that calls C with another procedure does not
disturb the outer call's buffer. On return it restores the
traceback's record of the current call, so an error after a
callback produces a complete traceback.

**Arrays.** An array block carries an element-kind word: 0 for
plain arrays of words or doubles, otherwise the element size with
flags for unsigned, real and ``_Bool``. Elements of typed arrays
are accessed through two routines, ``arr_get()`` and
``arr_set()``. Code that traverses list elements directly, such as
``sort()``, first replaces a typed array by a list of its values.

**Resumed calls under the compiler.** After each call, the
compiler's glue for loaded functions restores the procedure in its
argument list, so a resumed call, within ``every`` or with a
generator argument, calls the same function again. Both forms of
``loadfunc()`` share this glue.

.. _sec-portability:

10. Portability
===============

**libffi on every platform.** ``configure`` locates libffi through
pkg-config, in Homebrew's directories, or at the location given by
``--with-libffi``. The CI jobs for Linux, Alpine, macOS, FreeBSD,
Haiku and Windows install it and verify that the build includes
the interface, so a ``configure`` that fails to find the library
fails the job. The Debian, RPM and Arch packages are built with
it. A program can test whether its Unicon includes the interface:

.. code-block:: unicon

   if not (&features == "foreign function interface") then
      stop("this Unicon was built without libffi")

**Windows.** Unicon is linked statically on Windows, including
libffi from the MSYS2 package.

**Library names.** The bare-name search is implemented for each
family of systems (:ref:`section 4.6 <sec-libs>`), so one source
file names the same library on every platform:

.. code-block:: unicon

   $C
   "z" { char *zlibVersion(void) }
   $Cend

resolves to ``libz.so.1`` on Linux without the zlib development
package, ``libz.dylib`` on macOS and ``zlib1.dll`` on Windows,
with no ``$ifdef`` in the program.

**Link flags.** The translator builds C with ``-fPIC`` and
``-Wl,-z,defs`` on Linux and the BSDs other than OpenBSD, with
``-undefined dynamic_lookup`` and Homebrew's directories on macOS,
and with Unicon's run-time entry table on Windows for C in the
loadfunc convention. ``-z defs`` causes a misspelled function to be
detected at translation time:

.. code-block:: unicon

   $C
   int twice(int n) { return dobule(n); }
   $Cend

On Linux the C compiler warns about ``dobule`` and the linker
fails with ``undefined reference to `dobule'``; the translator
then reports ``the C in $C did not compile``. On macOS and
OpenBSD the library builds, and the error appears only when
``twice()`` is called, as a diagnostic from the system loader.

The following restrictions apply.

**Compiler paths containing spaces on Windows.** The translator
places the compiler name on the command line unquoted, so

.. code-block:: sh

   CC="C:/Program Files/LLVM/bin/clang.exe" unicon prog.icn

attempts to run ``C:/Program``. The compiler's directory should be
added to ``PATH`` and ``CC`` given the bare name:

.. code-block:: sh

   PATH="/c/Program Files/LLVM/bin:$PATH" CC=clang unicon prog.icn

**Run-time system access from inline C on Windows.** A Windows DLL
cannot resolve symbols in ``iconx`` by name. C in the loadfunc
convention reaches the run-time system through an entry table,
which does not include the functions behind ``IListVal`` and
``RListVal``. Inline C that uses only prototypes is unaffected. Of
the following two functions, which sum a list of integers, the
first works on every platform except Windows and the second on
every platform:

.. code-block:: unicon

   procedure main()
      L := [3, 4, 5]
      write(sum(L))          # 12, not on Windows
      write(sum2(L, *L))     # 12 everywhere
   end

   $C
   #include <stdlib.h>

   /* the loadfunc convention: IListVal calls into the run-time system */
   int sum(int argc, descriptor argv[])
   {
      int n, i, *a;
      long s = 0;
      ArgList(1);
      n = ListLen(argv[1]);
      a = malloc(n * sizeof(int));
      IListVal(argv[1], a);
      for (i = 0; i < n; i++) s += a[i];
      free(a);
      RetInteger(s);
   }

   /* a prototype: the list arrives as a C array */
   long sum2(const int a[], int n)
   {
      long s = 0;
      while (n-- > 0) s += a[n];
      return s;
   }
   $Cend

**Machines without a C compiler.** A program with inline C
requires a compiler on every translation, even when its
``prog-c.so`` was built elsewhere and copied into place:

.. code-block:: sh

   $ unicon prog.icn          # on a machine without cc
   sh: 1: cc: not found
   prog.icn: the C in $C did not compile

Translation against an existing ``prog-c.so`` is not supported.
Programs that only declare library functions require no
compiler, so a library declaration with ``as`` names, such as the
first example of :ref:`section 7.1 <sec-declare>`, translates on
such a machine.

**32-bit Windows.** Calls use the platform's default calling
convention. On 32-bit x86 Windows most system functions use
``stdcall``, which a prototype cannot specify. The following
declaration works on 64-bit Windows, which has a single calling
convention, and corrupts the stack on 32-bit Windows:

.. code-block:: unicon

   $C
   "user32" { int MessageBoxA(void *w, const char *text,
                              const char *title, unsigned type) }
   $Cend

On 32-bit Windows, a wrapper in the block includes
``<windows.h>``, so that the C compiler applies the correct
convention, and Unicon calls the wrapper:

.. code-block:: unicon

   $C
   #include <windows.h>
   int message_box(const char *text, const char *title)
   {
      return MessageBoxA(NULL, text, title, MB_OK);
   }
   $Cend

The wrapper requires a C compiler.

**Formatted I/O from the C runtime on Windows.** With the Universal
C Runtime, ``printf()``, ``sscanf()`` and the other members of the
``printf`` and ``scanf`` families are defined inline in the C
headers, and ``ucrtbase.dll`` does not export them, so
``loadfunc("c", "printf", ...)`` raises error 216 there. Inline C
calls them as any C does:

.. code-block:: unicon

   procedure main()
      show("%d items\n", 3)
   end

   $C
   #include <stdio.h>
   int show(const char *fmt, int n)
   {
      return printf(fmt, n);
   }
   $Cend

.. _sec-limits:

11. Limits
==========

A prototype cannot express every C declaration. Most of the
following restrictions can be avoided with a short C wrapper in a
``$C`` block, which Unicon calls in place of the function.

**Array results.** A function that returns ``int *`` or
``double *`` must be declared to return ``void *``, and its
elements are then not accessible from Unicon. Declared with its
actual result type, it produces error 205 at the first call:

::

   Run-time error 205
   a function cannot return an array (in int *first_primes(int n))

A wrapper copies the elements into an array supplied by the
caller:

.. code-block:: unicon

   procedure main()
      local a
      a := array(5, 0, "int")
      primes(a, *a)
      every writes(!a, " ")     # 2 3 5 7 11
      write()
   end

   $C
   static int table[] = {2, 3, 5, 7, 11, 13, 17, 19};
   static const int *prime_table(void) { return table; }

   void primes(int out[], int n)
   {
      const int *p = prime_table();
      int i;
      for (i = 0; i < n && i < 8; i++) out[i] = p[i];
   }
   $Cend

**Pointer output parameters.** A parameter such as ``char **``
or ``sqlite3 **`` can be declared and passed NULL, but Unicon
cannot provide storage in which C returns a pointer.
``strtol()`` reports the end of the number through such a
parameter; Unicon passes ``&null`` there, and a wrapper converts
the pointer to an offset when the position is required:

.. code-block:: unicon

   procedure main()
      local used
      write(strtol("42 apples", &null, 10))    # 42
      used := array(1, 0, "int")
      write(parse("0x1F rest", 16, used), " used ", used[1])  # 31 used 4
   end

   $C
   #include <stdlib.h>
   "c" { long strtol(const char *s, char **end, int base) }

   long parse(const char *s, int base, int used[])
   {
      char *end;
      long v = strtol(s, &end, base);
      used[0] = (int)(end - s);
      return v;
   }
   $Cend

For a handle, a one-element ``intptr_t`` array receives the
address as an integer, as in the ``sqlite3_open()`` call of
``sqlmini`` (:ref:`section 8.3 <sec-examples>`).

**Strings end at NUL.** C sees a ``char *`` argument only up to
its first NUL byte, and a ``char *`` result is copied up to its
first NUL. C receives a copy of a string argument and cannot
modify the original. Binary data is passed in arrays of
``unsigned char``:

.. code-block:: unicon

   procedure main()
      local s, b, i
      s := "ab\x00cd"
      write(strlen(s))                # 2: C stops at the NUL
      b := array(*s, 0, "uint8_t")
      every i := 1 to *s do b[i] := ord(s[i])
      write(crc32(0, b, *b))          # 4149218125, all five bytes
   end

   $C
   "c" { unsigned long strlen(const char *s) }
   "z" { unsigned long crc32(unsigned long crc,
                             const unsigned char buf[], unsigned len) }
   $Cend

**char * results are not freed.** The result is copied and the
pointer discarded, so ``"c" { char *strdup(const char *s) }``
leaks every string that ``strdup()`` allocates. Such a function
is declared to return ``void *``, and the program frees the
memory, as shown in :ref:`section 4.9 <sec-free>`.

**At most 32 parameters.** A longer prototype is error 205,
``too many parameters``. A wrapper can receive the arguments in an
array and pass them individually.

**long double and complex types.** ``"m" { long double
expl(long double x) }`` is error 205, ``long double is not
supported``. A wrapper computes in ``long double`` and returns a
``double``:

.. code-block:: unicon

   $C
   #include <math.h>
   double exp_ld(double x) { return (double)expl((long double)x); }
   $Cend

**Libraries are not unloaded, and bindings are not freed.**
Each call of the three-argument ``loadfunc()`` parses the
prototype and creates a new procedure, so a program should bind a
function once and retain the procedure:

.. code-block:: unicon

   every x := !data do
      write(loadfunc("m", "cbrt", "double cbrt(double)")(x))  # a binding per value

   cbrt := loadfunc("m", "cbrt", "double cbrt(double)")      # one binding
   every x := !data do write(cbrt(x))

A ``$C`` declaration binds at the first call and retains the
procedure (:ref:`section 7.1 <sec-declare>`).

**Sets and tables.** No C type corresponds to a set or a table.
Passed for a number, a string or an array, one raises error 101,
102, 103 or 108, as any value of the wrong type does. A cset
converts to a string for a ``char *`` parameter, as it does for a
built-in function.

**Digraphs and trigraphs.** The prototype parser does not accept
them, and the translator does not recognize them when it finds
the functions defined in a ``$C`` block: a function written with
them compiles but does not become a procedure.

**C is not checked.** An incorrect prototype, an excessive
length, or a pointer used after it is freed crashes the program
or corrupts its memory, as in C. Here the length is incorrect,
and ``memset()`` writes far past the end of the array:

.. code-block:: unicon

   $C
   "c" { void *memset(unsigned char buf[], int c, unsigned long n) }
   $Cend
   ...
   b := array(4, 0, "uint8_t")
   memset(b, 255, 4096)       # 4096 bytes into a 4-byte array

.. _sec-testing:

12. Testing and status
======================

12.1 The test suite
-------------------

The interface has 25 test programs with expected output. They
use a common test library and are skipped, with a message, in a
build without the interface.

.. list-table:: Interface tests
   :header-rows: 1

   * - Test
     - What it covers
   * - ``ffitypes``
     - integers of every width at their limits, ``_Bool``, reals, mixed and ten-parameter calls, strings (UTF-8, NULL both ways), ``void``, extra arguments, generator arguments
   * - ``ffierrors``
     - twenty-five bad prototypes and layouts with their reasons; wrong and out-of-range arguments
   * - ``ffiptr``
     - typed pointers, NULL results, the wrong pointer type, ``void *`` both ways
   * - ``ffiarrays``
     - arrays in place, lists copied in and back, ``const``, narrower element types, bad elements
   * - ``ffityped``
     - typed arrays in place and copied, values that do not fit on the way back, ``_Bool`` against ``uint8_t``, values too big for a ``float``
   * - ``ffipinned``
     - C keeps a pointer into arrays made by ``array()`` through collections
   * - ``ffithreadgc``
     - other threads collect during a call; a held array gives error 220; arrays made by ``list()`` are copied back
   * - ``ffithreads``
     - four threads call the same bound functions
   * - ``ffierrno``
     - ``&errno`` after calls that set ``errno``, leave it alone, and fail
   * - ``ffifree``
     - a ``void *`` result read through a C helper and freed
   * - ``ffivarargs``
     - ``...``: ``int`` and ``long long`` at their edges, reals, strings, NULL, ``[type, value]`` lists with promotions, typed pointers and ``sscanf()`` into an array and a list, wrong and out-of-range values
   * - ``ffistruct``
     - structs by value and by pointer, results, ``as``, ``const``, a field the struct does not list, ``char`` arrays, ``void *`` fields, a layout written by hand, wrong records and field values
   * - ``fficallback``
     - procedures as pointers to functions: ``qsort()``, every argument and result kind, struct pointers written back, NULL, nesting, a collection while C holds an array, failures and wrong results
   * - ``fficbconcur``
     - several threads in callbacks at the same time, each with its own results
   * - ``fficbthread``
     - a procedure called from a thread that C started
   * - ``ffilibc``
     - glibc and libm by file name, ``FILE *`` (Linux only)
   * - ``ffibare``, ``ffidotted``
     - bare library names; a dotted name with two versions, of which the newer must be chosen
   * - ``cdecl``
     - ``$C`` declarations, ``as``, a ``.c`` entry
   * - ``cinline``
     - inline C, ``static``, two blocks in one file, the loadfunc convention, ``#include`` beside the source
   * - ``cinclude``
     - ``$include`` of a ``.c`` file and of headers with and without a ``.c`` file; constants from ``#define`` and ``enum``
   * - ``cplusplus``
     - C++ in ``$C``: ``extern "C"`` definitions alone and in a block, the loadfunc convention, an exception caught inside (skipped without a C++ compiler)
   * - ``cthreadgc``
     - ``LeaveRuntime()`` and ``EnterRuntime()``: other threads collect during a wait in the loadfunc convention, and the argument is read again after
   * - ``cerrors``
     - the translator's messages
   * - ``cdemos``
     - the ``ringstat`` and ``mandel`` examples, cut down to output that is the same everywhere

Arrays are also tested in builds without libffi: ``bigarray``
covers arrays from ``array()`` and ``list()``, error 220 and the
release of memory; ``typedarray`` covers every element type at
its limits, sections, copies and the operations that produce
lists; ``arrayq`` covers the message queue operators on arrays.

12.2 Platforms
--------------

The 25 tests pass on Ubuntu 24.04 (x86_64, gcc 13.3, libffi from
the distribution) under the interpreter and under the compiler
(``unicon -C -fa``). Six of the seven example programs were built
and run on the same system; their output appears in
:ref:`section 8 <sec-examples>`. ``gpioblink`` was run against
libgpiod on a system with no GPIO chip
(:ref:`section 8.7 <sec-examples>`).

The CI jobs run the tests on the other Linux distributions,
Alpine on x86 and emulated riscv64, macOS on Intel and ARM,
FreeBSD, Haiku, Windows (UCRT64), arm64 under the thread stress
job, and a thread sanitizer build. The macOS, BSD and Haiku jobs
skip ``ffilibc``, which names glibc's libraries. The Windows jobs
also skip ``cinline``, which requires the run-time entries
described in :ref:`section 10 <sec-portability>`, ``cerrors``,
which runs the translator through ``sh``, and ``fficbthread``,
which starts a POSIX thread. Builds without threads skip
``ffithreads``, ``ffithreadgc``, ``cthreadgc``, ``fficbthread`` and
``fficbconcur``.

.. _sec-future:

13. Future work
===============

**Persistent callbacks.** GUI and audio libraries retain a
function pointer and call it later, often from their own threads.
Supporting them requires a pointer that remains valid until the
program releases it, and a means of running the procedure on a
Unicon thread, for example through a message queue.

**Structure layouts.** Nested structs, numeric array fields and
unions in a layout, and lists of records as arrays of structs.

**Pointer output parameters and array results.** Receiving a
typed pointer through a parameter, and reading the elements behind
a pointer result, would remove the two wrappers shown in
:ref:`section 11 <sec-limits>`.

**Constant expressions.** ``$include`` of a header defines
literal constants only. Constants defined by expressions, casts
or conditional sections could be evaluated by the C compiler.

**Windows.** Compiler paths containing spaces, the remaining
run-time entries for inline C, and a calling convention keyword
for 32-bit builds (:ref:`section 10 <sec-portability>`).

**Translation without a compiler.** A mode in which the
translator uses an existing ``prog-c.so`` would allow a program
with inline C to be translated on a machine without a C compiler.
Comparing the C text with the text the library was built from
would also avoid rebuilding the library on every translation.

**Inline C in compiled programs.** Under ``iconc`` the C of a
``$C`` block could be compiled into the executable instead of a
shared library.

Acknowledgments
===============

This interface builds on the work of others. U. Batchu
designed the first ``$C`` interface. Kostas N. Oikonomou, who
joined Bell Labs in 1982 and was at AT&T Labs Research from
2003 to 2020, rebuilt it as ``cip.nw``, gave ``$C`` its
present form, and is one of the authors of ``icall.h`` with
Gregg Townsend and others. Brian Tiffin called C from
Unicon through libffi in his book *Unicon Programming*, and the
lists that give an argument after ``...`` its C type come from
his ``uniffi``. The ``sqlite``, ``SHA`` and ``bitman`` plugins
and the libgpiod v2 work of Don Ward, one of the authors of
``icall.h``, and their requirements, influenced this interface.
This work is also made possible by
libffi :cite:`libffi`.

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

.. bibliography:: utr31.bib
