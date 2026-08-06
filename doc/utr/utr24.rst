:title: The Unicon Preprocessor
:author: Jafar Al-Gharaibeh
:trnumber: 24
:date: April 2026
:copyright: 2026, Jafar Al-Gharaibeh
:abstract: Every Unicon source file passes through a line-oriented
   preprocessor before it is compiled. This report is a reference
   for that preprocessor: its directives and symbols, object-like
   and function-like $define macros, macro calls and definitions
   that span lines, triple-quoted multiline strings, and the
   built-in assert with its testing, debugging and release modes
   and run-time error 219. A final section summarizes the
   implementation.
:keywords: Unicon, preprocessor, macros, triple-quoted strings,
   assertions, run-time error 219, technical report.
:docclass: report
:organization: Unicon Project
:contact: http://unicon.org

.. _sec-pp-intro:

1. Introduction
===============

The Unicon translator runs a preprocessor over every source file
before lexical analysis. The preprocessor works on lines of text.
It carries out the ``$`` directives, replaces macro names, and
rewrites a small number of source forms into plain Unicon. It
does not parse expressions; it recognizes identifiers, string and
cset literals, and comments, and leaves everything else alone.

The preprocessor provides:

- directives for definitions, conditional compilation, file
  inclusion and line control (:ref:`section 2 <sec-pp-directives>`);
- object-like and function-like macros, with calls and
  definitions that may span lines (:ref:`section 3 <sec-pp-macros>`);
- triple-quoted string literals that span lines
  (:ref:`section 4 <sec-pp-triple>`);
- a built-in ``assert`` that a program turns on, with testing,
  debugging and release modes (:ref:`section 5 <sec-pp-assert>`), and
  run-time error 219, the error that reports a failed assertion
  (:ref:`section 6 <sec-pp-error219>`).

:ref:`Section 7 <sec-pp-impl>` is a short description of the
implementation for maintainers.

The preprocessor derives from Bob Alexander's preprocessor for
Jcon :cite:`Alexander:Jcon-preproc`. The directives are also
listed in *Programming with Unicon* :cite:`Jeffery:PwU` and in the
language reference :cite:`Jeffery:UTR8`. This report is formatted
as a Unicon Technical Report :cite:`Jeffery:UTR15`.

To see what the preprocessor produces for a file, run
``unicon -E file.icn``; the preprocessed source is written to
standard output.

.. _sec-pp-summary:

1.1 Summary of language changes
-------------------------------

The built-in ``assert`` and the extensions to macros add the
following to the language. No built-in function or keyword is
added; the existing error keywords take on a use in testing
mode.

**Built-in macro**

.. list-table::
   :header-rows: 1

   * - Name
     - Description
   * - ``__assert(condition[, label])``
     - Checks that ``condition`` succeeds. A program calls it as
       ``assert`` after ``$define assert``, ``$define assert
       __assert`` or ``-Dassert``
       (:ref:`section 5.1 <sec-pp-assert-on>`). The optional
       ``label`` is added to the message of a failed check, and a
       failed single comparison also shows the values of its two
       operands (:ref:`section 5.3 <sec-pp-assert-check>`).

**Predefined and mode symbols**

.. list-table::
   :header-rows: 1

   * - Symbol
     - Description
   * - ``__test__``
     - Selects testing mode: a failed check is reported, recorded
       with its traceback and fails out of the enclosing procedure;
       the recorded failures are listed when the program ends
       (:ref:`section 5.4 <sec-pp-assert-test>`).
   * - ``__debug__``
     - Selects debugging mode, unless ``__test__`` is also
       defined: a failed check is run-time error 219
       (:ref:`section 5.5 <sec-pp-assert-debug>`).
   * - neither
     - Release mode: each call is ``()`` and its arguments are not
       evaluated (:ref:`section 5.6 <sec-pp-assert-release>`).
   * - ``__assert``
     - Defined while the built-in is present, so ``$ifdef
       __assert`` tells whether it is available; ``$undef
       __assert`` removes it
       (:ref:`section 5.7 <sec-pp-assert-names>`).

**Run-time behavior**

.. list-table::
   :header-rows: 1

   * - Item
     - Description
   * - Run-time error 219
     - New error, ``assertion failed``, with the condition, the
       values and the label in its message
       (:ref:`section 6 <sec-pp-error219>`).
   * - ``&errornumber``, ``&errortext``, ``&errorvalue``
     - Set to 219 and a description of the check by a failed
       testing-mode check, whatever the value of ``&error``.
   * - Exit status
     - A program that recorded testing-mode failures lists them
       on standard error when it ends and exits with a failure
       status.
   * - ``()`` statement
     - For the interpreter, the translator generates no code for
       a ``()`` statement, so a release-mode ``assert`` costs
       nothing at run time.

**Macro syntax**

.. list-table::
   :header-rows: 1

   * - Form
     - Description
   * - Multiline call
     - A function-like macro call may span lines without a
       continuation character
       (:ref:`section 3.3 <sec-pp-args>`).
   * - Argument substitution
     - Changed: an argument replaces its parameter in
       parentheses, unless it is a single token, a sequence of
       expressions, a subscript range, a case clause or a
       declaration (:ref:`section 3.3 <sec-pp-args>`).
   * - ``$define ... \``
     - A ``$define`` line that ends with a backslash continues on
       the next line (:ref:`section 3.4 <sec-pp-continuation>`).
   * - Macro that names a macro
     - An object-like macro whose value is the name of a
       function-like macro takes the call that follows it
       (:ref:`section 3.6 <sec-pp-alias>`).
   * - Reserved names
     - Inside a checked ``assert``, the names ``runerr`` and
       ``__assert_v`` refer to the built-in function and to a
       local variable of the expansion
       (:ref:`section 5.3 <sec-pp-assert-check>`).
   * - New error messages
     - ``directive inside a macro invocation`` and ``unterminated
       $define (line continuation)``
       (:ref:`section 3.8 <sec-pp-macro-errors>`).

.. _sec-pp-directives:

2. Directives and symbols
=========================

A directive is a line whose first character, after optional white
space, is ``$``, followed by the directive name. A ``#`` comment
may follow the directive on the same line.

.. list-table::
   :header-rows: 1

   * - Directive
     - Meaning
   * - ``$define name value``
     - Defines an object-like macro: ``name`` is replaced by
       ``value`` (:ref:`section 3.1 <sec-pp-objmacros>`).
   * - ``$define name(p1, p2, ...) body``
     - Defines a function-like macro
       (:ref:`section 3.2 <sec-pp-fmacros>`).
   * - ``$undef name``
     - Removes the definition of ``name``, of either kind. It is
       not an error if ``name`` is not defined.
   * - ``$ifdef name``, ``$ifndef name``
     - Compiles the lines that follow only if ``name`` is defined
       (``$ifdef``) or is not defined (``$ifndef``).
   * - ``$else``
     - Switches to the other branch of the enclosing ``$ifdef`` or
       ``$ifndef``.
   * - ``$endif``
     - Ends the enclosing ``$ifdef`` or ``$ifndef``.
   * - ``$include "file"``
     - Reads ``file`` at this point.
   * - ``$line n "file"``, ``#line n "file"``
     - Sets the line number, and optionally the file name, that
       the compiler and the run-time system report. The line after
       the directive is line ``n`` + 1.
   * - ``$error text``
     - Reports ``text`` as a compilation error.
   * - ``$ITRACE n``
     - Sets ``&trace`` in the translator itself; an aid for
       debugging the translator.
   * - ``$C`` ... ``$Cend``
     - Hands the enclosed lines of C declarations to the
       translator's C interface, which replaces them with
       generated Unicon code.

An unknown directive name is an error. ``#line`` is the only
directive that begins with ``#``; any other line that begins with
``#`` is a comment.

.. _sec-pp-symbols:

2.1 Predefined symbols and ``-D``
---------------------------------

The translator predefines a symbol with the value ``1`` for each
feature of the Unicon installation, taken from ``&features``; for
example ``_UNIX``, ``_MS_WINDOWS``, ``_POSIX``, ``_GRAPHICS``,
``_CONCURRENT``, ``_LARGE_INTEGERS`` and ``_SSL``. ``__DATE__`` and
``__TIME__`` are string literals that hold the date and the time
of compilation.

The command-line option ``-Dname`` defines ``name`` with the
value ``1``, and ``-Dname=value`` defines it with the given
value, as if by a ``$define`` at the top of every file. The
option applies to the files named after it on the command line:

.. code-block:: text

   unicon -DLEVEL=2 -Dassert prog.icn

A ``$define`` in a file that gives a ``-D`` symbol a different
value is a redefinition error (:ref:`section 3.5 <sec-pp-redef>`). A
file that may be compiled either way guards its own definition:

.. code-block:: unicon

   $ifndef LEVEL
   $define LEVEL 1
   $endif

.. _sec-pp-cond:

2.2 Conditional compilation
---------------------------

``$ifdef`` and ``$ifndef`` test whether a name is defined, as an
object-like or a function-like macro; the value does not matter.
Conditionals nest. Lines in a branch that is not selected are
discarded: no macro is expanded in them, and directives other
than the conditional ones are ignored. There is no conditional
directive that evaluates an expression, and no ``$elif``.

Each file must close the conditionals it opens. A conditional
that is still open at the end of a file, or an ``$else`` or
``$endif`` without an open conditional in the same file, is an
error.

.. code-block:: unicon

   $ifdef _UNIX
   $define SEPARATOR "/"
   $else
   $define SEPARATOR "\\"
   $endif

.. _sec-pp-include:

2.3 Including files
-------------------

``$include "file"`` reads the named file as if its lines stood in
place of the directive. Write the file name in quotes. The file
is looked for in the current directory, then in the directory of
the including file, then in the directories on ``LPATH``.
Definitions made in an included file remain in effect after it.
A file that includes itself, directly or through other files, is
an error.

.. _sec-pp-macros:

3. Macros
=========

.. _sec-pp-objmacros:

3.1 Object-like macros
----------------------

``$define name value`` defines ``name``. From there on, each
occurrence of ``name`` as a whole identifier is replaced by
``value``. The value is the rest of the line, without leading and
trailing white space and without a trailing ``#`` comment; it may
be empty. A ``#`` inside a string or cset literal is not a
comment.

.. code-block:: unicon

   $define LIMIT 10
   $define GREETING "hello"   # a comment, not part of the value
   procedure main()
      write(GREETING, " ", LIMIT + 1)
      write("LIMIT is not replaced in a string")
   end

Output::

   hello 11
   LIMIT is not replaced in a string

Names are not replaced inside string and cset literals or in
comments. The replacement text is scanned again, so a value may
use other macros. A name is not replaced again inside its own
expansion, so a definition that refers to itself, directly or
through other macros, does not loop.

.. _sec-pp-fmacros:

3.2 Function-like macros
------------------------

``$define name(p1, p2, ...) body`` defines a macro with
parameters. A call ``name(a1, a2, ...)`` is replaced by ``body``
with each parameter replaced by the text of the matching
argument. Each argument is put in parentheses as it is
substituted (:ref:`section 3.3 <sec-pp-args>`), so a parameter
needs no parentheses of its own in the body. The body is not put
in parentheses: write them around a body that is an expression
with operators, so that ``SUM(1, 2) * 3`` is ``(1 + 2) * 3``.

.. code-block:: unicon

   $define SUM(a,b) (a + b)
   $define TWICE(x) SUM(x,x)
   $define ZERO() 0
   procedure main()
      write(SUM(2, 3))
      write(TWICE(5))
      write(ZERO())
   end

Output::

   5
   10
   0

The rules for a definition are:

- The ``(`` must follow the name immediately. With a space,
  ``$define SUM (a,b) ...`` defines an object-like macro whose
  value starts with ``(a,b)``.
- The parameter list may be empty. Parameter names must be
  distinct.
- Parameters are replaced in the body as whole identifiers, and
  not inside string or cset literals.

The rules for a call are:

- Spaces and tabs are allowed between the name and ``(``. A
  function-like macro name that is not followed by ``(`` on the
  same line is not a call and is left as written.
- The number of arguments must equal the number of parameters.
- The expansion is scanned again, so the body and the arguments
  may contain other macro calls. A macro is not expanded again
  inside its own expansion, and that includes its arguments: in
  ``SUM(SUM(1,2),3)`` the inner ``SUM(1,2)`` is left as written.
  Write such a nest with a second macro, or without one.

.. _sec-pp-args:

3.3 Arguments and multiline calls
---------------------------------

Arguments are separated by commas at the top level of the call.
A comma inside ``( )``, ``[ ]`` or ``{ }``, or inside a string or
cset literal, does not separate arguments, so ``M(L[1,2])`` and
``M(f(x,y))`` each pass one argument. White space after an
argument is removed; white space and line breaks before it are
kept.

Each argument replaces its parameter in parentheses, so it keeps
its meaning whatever operators stand next to the parameter in the
body. With ``$define DOUBLE(x) x * 2``, ``DOUBLE(1 + 2)`` is
``(1 + 2) * 2``, which is 6. An argument is left as written when
it is empty or a single token: an identifier, a keyword, a
literal, an operator, or text that is already in parentheses as
a whole. Text that is not one expression is also left as
written: a sequence of expressions, separated by semicolons or by
line breaks; a subscript range such as ``2:4`` or ``2+:2``; a
case clause such as ``1: "one"``; and text that begins with a
declaration word such as ``local``. So
``$define BLOCK(body) { body }`` takes ``BLOCK(f(); g())``, and
``$define SUB(s,r) s[r]`` takes ``SUB(s, 2:4)``. The
parentheses change nothing else, because a
parenthesized expression has the value, and the variable, of the
expression inside it: ``SET1(L[2])`` with
``$define SET1(v) v := 1`` assigns to ``L[2]``.

A call may span lines; no continuation character is needed. The
preprocessor reads lines until it finds the closing ``)``.

.. code-block:: unicon

   $define ID(x) x
   $define WRAP3(a,b,c) (a || "|" || b || "|" || c)
   $define SUM(a,b) (a + b)
   procedure main()
      write(ID("a,b"))
      write(WRAP3("a,b", "c(d)", [1,2][2]))
      write(SUM(1,      # a comment inside a call
         2))
   end

Output::

   a,b
   a,b|c(d)|2
   3

Inside a call:

- A ``#`` comment ends its line and is not part of the argument.
- A backslash is ordinary argument text.
- A string or cset literal continues on the next line only with
  the usual trailing ``_``. A triple-quoted string
  (:ref:`section 4 <sec-pp-triple>`) may be an argument and may span
  lines.
- A directive cannot appear inside a call; a line that begins
  with one is an error. To vary a call with ``$ifdef``, put the
  whole call in each branch.
- The call must end in the file in which it starts.
- An empty argument before a comma, as in ``SUM3(1,,3)``, is an
  error. White space alone between the parentheses is no
  arguments, so ``ZERO( )`` is the same as ``ZERO()``, and an
  empty last argument is dropped, so ``SUM(1, )`` has one
  argument.

.. _sec-pp-continuation:

3.4 Continuing a ``$define`` with ``\``
---------------------------------------

A ``$define`` line that ends with a backslash continues on the
next line. This holds for object-like and function-like macros.
The backslash and the line break are removed and the two lines
are joined; nothing else is added or removed, so the leading
white space of the next line is part of the value, and a string
literal may run across the join.

.. code-block:: unicon

   $define GREETING "hello " || \
   "there"
   $define SPLIT "hel\
   lo"
   $define SUMCONT(a,b) (a + \
                         b)
   procedure main()
      write(GREETING)
      write(SPLIT)
      write(SUMCONT(2, 3))
   end

Output::

   hello there
   hello
   5

The backslash must be the very last character of the line; a
backslash followed by anything, including a space, does not
continue the line, so a value that ends with the ``\`` operator,
as in ``$define NONNULL \``, needs a space or a comment after
it. A ``#`` comment ends the definition: when the
line has a comment, a backslash at the end of the comment does
not continue it.

.. code-block:: unicon

   $define ONE 1    # this comment ends the definition \
   $define TWO 2
   procedure main()
      write(ONE + TWO)
   end

Output::

   3

A continued definition must end in the file in which it starts.

.. _sec-pp-redef:

3.5 Redefinition, ``$undef`` and ``$ifdef``
-------------------------------------------

Defining an object-like macro again with the same value, or a
function-like macro again with the same parameters and body, is
allowed. Defining it again with a different value or body is an
error; use ``$undef`` first. A name is either object-like or
function-like. Defining a name as the other kind replaces the
earlier definition.

``$undef`` removes a macro of either kind, and ``$ifdef`` and
``$ifndef`` see both kinds:

.. code-block:: unicon

   $define SUM(a,b) (a + b)
   $ifdef SUM
   $define HAS_SUM "yes"
   $endif
   $undef SUM
   $ifndef SUM
   $define STILL "no"
   $endif
   procedure main()
      write(HAS_SUM, " ", STILL)
   end

Output::

   yes no

.. _sec-pp-alias:

3.6 A macro that names a function-like macro
--------------------------------------------

When the value of an object-like macro is the name of a
function-like macro, a call written with the object-like name is
a call of the function-like macro, as in C:

.. code-block:: unicon

   $define SUM(a,b) (a + b)
   $define PLUS SUM
   procedure main()
      write(PLUS(2, 3))
   end

Output::

   5

This is how ``$define assert __assert`` makes ``assert(...)`` a
call of the built-in (:ref:`section 5 <sec-pp-assert>`). The rule
follows a chain of such names: after ``$define ADD PLUS``,
``ADD(2, 3)`` is also a call of ``SUM``.

.. _sec-pp-lines:

3.7 Line numbers
----------------

Macro expansion does not disturb line numbers. ``&line`` in the
text of a macro is the line of the call, not a line of the
definition. A call that spans lines counts as its first line, and
text after it has its own line number, whether it follows on the
call's last line or on a later line:

.. code-block:: unicon

   $define WHERE &file || ":" || &line
   $define LOG(msg) write(WHERE, " ", \
                          msg)
   procedure main()
      LOG("first")

      LOG("second" ||
          " call"); write(&line)
      write(&line)
   end

Output, for a file named ``log.icn``::

   log.icn:5 first
   log.icn:7 second call
   8
   9

The exception is text on the call's last line that continues the
expression of the call, as in ``F(a,`` newline ``b)[1]`` or
``F(a,`` newline ``b) + 1``: the rest of that line counts as
the call's first line too.

.. _sec-pp-macro-errors:

3.8 Error messages
------------------

Preprocessor errors stop the compilation. Each is reported with
the file and line. An error in a call that spans lines is
reported at the line on which the call starts.

.. list-table::
   :header-rows: 1

   * - Message
     - Cause
   * - ``redefinition of NAME``
     - A ``$define`` that changes an existing definition of the
       same kind. For an object-like macro the message also shows
       the current value.
   * - ``expected parameter name in $define``,
       ``expected ',' or ')' in $define parameter list``,
       ``duplicate parameter name in $define``
     - A malformed parameter list.
   * - ``unterminated string in $define``
     - A string or cset literal left open in a value or body.
   * - ``unterminated $define (line continuation)``
     - The file ends after a ``\`` continuation.
   * - ``wrong number of args in macro call to NAME``
     - A call with too few or too many arguments.
   * - ``empty macro argument``
     - Nothing before a comma in a call.
   * - ``unterminated macro invocation``
     - The file ends before the closing ``)`` of a call.
   * - ``unterminated string in macro invocation``
     - A string or cset literal left open at the end of a line
       inside a call, without a trailing ``_``.
   * - ``unterminated triple-quoted string``
     - The input ends before the closing ``"""``.
   * - ``directive inside a macro invocation``
     - A line inside a call that begins with a directive.

.. _sec-pp-triple:

4. Triple-quoted strings
========================

A string literal that begins and ends with ``"""`` may span
lines. Everything between the delimiters is the value of the
string, exactly as written: line breaks and indentation are kept,
a backslash is an ordinary character and does not begin an escape
sequence, and text that looks like a comment, a directive or a
macro name is string content.

.. code-block:: unicon

   procedure main()
      local x
      x := """line one
   line two"""
      write(x)
      x := """
   $ifdef __debug__
   # inside the string
   $endif
   """
      write("[", x, "]")
   end

Output::

   line one
   line two
   [
   $ifdef __debug__
   # inside the string
   $endif
   ]

The one special sequence is ``\"\"\"``, a backslash before each
of three quotes, which stands for three double quotes in the
string. A single backslash before the closing delimiter is an
ordinary character, so a string may end with a backslash. Inside
an ordinary ``"..."`` or ``'...'`` literal, three double quotes
have no special meaning.

.. code-block:: unicon

   procedure main()
      write("""escaped triple: \"\"\" inside""")
      write("contains \"\"\" literally")
      write("[", """ends-with-backslash\""", "]")
      write(*"""a\nb""")
   end

Output::

   escaped triple: """ inside
   contains """ literally
   [ends-with-backslash\]
   4

A triple-quoted string does not disturb line numbers: the
statement that holds it, and any code after the closing
delimiter on the same line, is reported at the line on which the
string opens, and the lines after it keep their own numbers. A
triple-quoted string may be an argument of a macro call. A
string that is not closed by the end of the input is an error.

.. _sec-pp-assert:

5. Built-in ``assert``
======================

The preprocessor has one built-in macro, ``__assert``. A call
``__assert(condition)`` or ``__assert(condition, label)`` checks
that ``condition`` succeeds. What a failed check does, and whether
there is a check at all, depends on the mode in which the file is
compiled (:ref:`section 5.2 <sec-pp-assert-modes>`).

In most programs, ``$define assert`` at the top of the file and
``-D__debug__`` on the command line are all that is needed:

.. code-block:: unicon

   $define assert
   procedure average(L)
      local s
      assert(*L > 0, "empty list")
      s := 0
      every s +:= !L
      return s / *L
   end
   procedure main()
      write(average([2, 4, 6]))
      write(average([]))
   end

Compiled with ``unicon -D__debug__ average.icn``, the second call
stops the program at the check:

.. code-block:: text

   4
   [average.icn:4] assertion failed: *L > 0 (0 > 0), empty list
   Traceback:
      main()
      average(list_3 = []) from line 11 in average.icn
      assert(*L > 0, "empty list") from line 4 in average.icn

Compiled without ``-D__debug__``, the check is gone and costs
nothing; the second call then divides by zero. With
``-D__test__`` instead, a failed check is reported and recorded,
the program goes on, and the failures are listed when it ends
(:ref:`section 5.4 <sec-pp-assert-test>`). The sections that
follow give the details.

.. _sec-pp-assert-on:

5.1 Turning ``assert`` on
-------------------------

``assert`` is not defined by default. It is an ordinary
identifier, and a program is free to use the name for a
procedure, method or variable of its own. A program makes
``assert(...)`` the built-in check in any of these ways:

.. list-table::
   :header-rows: 1

   * - Form
     - Where
   * - ``$define assert``
     - In the source file, before the first use.
   * - ``$define assert __assert``
     - The same, written in full.
   * - ``-Dassert``
     - On the ``unicon`` command line, for the files named after
       it.

The forms mean the same and may be combined; ``-Dassert``
together with ``$define assert`` in the file is not a
redefinition. ``-Dassert=``, with an empty value, is the same as
``-Dassert``. ``$undef assert`` makes ``assert`` an ordinary
identifier again, and a later ``$define assert`` turns the
built-in back on. The built-in can also be called as
``__assert(...)``, whether or not ``assert`` is defined.

.. _sec-pp-assert-modes:

5.2 Modes
---------

Two symbols select the mode.

.. list-table::
   :header-rows: 1

   * - Mode
     - Selected by
     - A failed check
   * - Testing
     - ``__test__`` is defined
     - Writes a message to standard error, records the failure
       with a traceback, and fails out of the enclosing procedure
       or method. The program continues; when it ends, it lists
       the recorded failures and exits with a failure status.
   * - Debugging
     - ``__debug__`` is defined and ``__test__`` is not
     - Raises run-time error 219. The program stops with a
       message and a traceback.
   * - Release
     - Neither is defined
     - There is no check. The call expands to ``()`` and its
       arguments are not evaluated.

Define the symbols in the file (``$define __debug__``) or on the
command line (``-D__debug__``). The mode is decided where each
call is expanded, so it follows the usual rules for ``$define``
and ``$undef``.

The two symbols are independent: defining one does not define
the other. When both are defined the mode is testing.

A file may set its own mode with ``$define __debug__`` and still
be compiled with ``-D__debug__``; the two are not a redefinition.
The same holds for ``__test__``.

.. _sec-pp-assert-check:

5.3 The check
-------------

The check follows Unicon's success and failure, not a Boolean
value: ``assert(expr)`` passes if ``expr`` succeeds, whatever
value it produces. To assert that an expression fails, write
``assert(not (expr))``. The condition is evaluated once, as a
bounded expression; it is not resumed. ``assert()``, with no
condition, passes.

In the checked modes a call that passes produces ``&null``. In
every mode a call is a single expression, so it can stand
wherever a statement can, including as the ``then`` or ``else``
branch of an ``if``. A call is written with parentheses; there
is no form without them.

.. code-block:: unicon

   $define __debug__
   $define assert
   procedure main()
      local x
      x := 1
      assert(x = 1)
      assert(not (x = 2))
      assert(2 === 1 + 1, "1 + 1 = 2")
      if x > 0 then assert(x < 10) else assert(x > -10)
      write("ok")
   end

Output::

   ok

Macros in the condition and the label are expanded, and an
``assert`` may be used in the body of another macro.

**The label.** The optional second argument is a label that is
added to the message of a failed check. It is evaluated only
when the check fails, so it may be an expression that builds a
message. Arguments after the label are ignored.

.. list-table::
   :header-rows: 1

   * - Label
     - In the message
   * - A string
     - The string.
   * - A number or cset
     - Its string value.
   * - An empty string, ``&null``, any other value, or an
       expression that fails
     - Nothing; the message has no label.

The label is evaluated at most once: a generator gives only its
first value.

**The condition text.** The message shows the condition as it is
written in the source, without surrounding white space and
without parentheses around the whole of it. A triple-quoted
string is shown as an ordinary string literal. In the body of
another macro the condition is shown with that macro's
parameters replaced: with ``$define CHECK(v) assert(v > N)``,
``CHECK(2)`` shows ``2 > N``. A call
that spans lines, including a string literal continued with
``_``, is shown on one line and is reported at the line on which
it starts.

**The values.** When the condition is a single comparison, a
failed check also shows the values of its two operands, as
``image()`` gives them, in parentheses after the condition:

.. code-block:: unicon

   $define __test__
   $define assert
   procedure check(s)
      assert(s == "help", "greeting")
   end
   procedure main()
      check("hello")
   end

reports::

   [vals.icn:4] assertion failed: s == "help" ("hello" == "help"), greeting

A single comparison is one of the operators ``=``, ``~=``,
``<``, ``<=``, ``>``, ``>=``, ``==``, ``~==``, ``<<``, ``<<=``,
``>>``, ``>>=``, ``===`` and ``~===`` between two operands that
contain no operator of lower precedence: ``x = 3``,
``*L > 0`` and ``(x + 1) * 2 = 7`` qualify; ``1 < x < 2``,
``x = 1 | x = 5`` and ``a = b & c = d`` do not. An operand that
uses a macro does not qualify either, since the text of a macro
can change how the comparison is grouped. The operands are
evaluated once and compared as the comparison alone compares
them, so a check of a comparison passes and fails exactly as it
would without the values.

The values are left out when they read the same as the condition
(``2 = 3``) and when an operand fails, so that there is no pair
to show. With a generator in an operand, they are the last pair
compared. An image longer than 80 bytes is shortened to its
first 77 bytes and ``...``, which can cut an escape sequence
such as ``\x1b`` short. The ``assert`` line of a
traceback shows the call as written, without the values.

The check of a comparison keeps its two values in a local
variable named ``__assert_v``, and the checked modes call the
built-in function ``runerr``. A program should not use either
name for a variable.

.. _sec-pp-assert-test:

5.4 Testing mode
----------------

In testing mode a failed check writes

::

   [file:line] assertion failed: condition (values), label

to standard error and then fails out of the procedure or method
that holds the ``assert``, as a ``fail`` expression at that point
would. The caller continues, so a test driver that keeps each
group of checks in its own procedure runs all of them. Each
failure is also recorded with its traceback. When the program
ends, it writes the number of failed checks and the recorded
failures to standard error, and its exit status is a failure:

.. code-block:: unicon

   $define __test__
   $define assert
   procedure withdraw(balance, amount)
      assert(amount > 0, "positive amount")
      assert(amount <= balance, "overdraft")
      return balance - amount
   end
   procedure main()
      write(withdraw(100, 30))
      write(withdraw(100, 130))
      write(withdraw(100, -5))
      write(withdraw(50, 20))
      write("done")
   end

Output, for a file named ``bank.icn``::

   70
   [bank.icn:5] assertion failed: amount <= balance (130 <= 100), overdraft
   [bank.icn:4] assertion failed: amount > 0 (-5 > 0), positive amount
   30
   done

   2 assertions failed:
   [bank.icn:5] assertion failed: amount <= balance (130 <= 100), overdraft
   Traceback:
      main()
      withdraw(100,130) from line 10 in bank.icn
      assert(amount <= balance, "overdraft") from line 5 in bank.icn

   [bank.icn:4] assertion failed: amount > 0 (-5 > 0), positive amount
   Traceback:
      main()
      withdraw(100,-5) from line 11 in bank.icn
      assert(amount > 0, "positive amount") from line 4 in bank.icn

The two calls that fail a check fail, so ``write`` writes nothing
for them, and the program goes on to the next call.

Only the first failed check in a procedure is reported, because
the procedure ends there. A check that fails in ``main`` ends the
program. Failed checks are recorded in every thread of a program;
the list comes when the program ends, whether it ends normally,
with ``exit()`` or ``stop()``, or with a run-time error. A
program with no failed checks writes no list and keeps its exit
status. A process made by ``fork()`` starts with no recorded
failures; those made before the fork are listed by the parent.

A testing-mode ``assert`` stands for a ``fail`` expression, so it
is allowed only where ``fail`` is. In the expression of a
``create`` it is a compile-time error (``invalid context for
return or fail``); put the check in a procedure that the
co-expression calls instead.

A failed check also sets ``&errornumber`` to 219 and
``&errortext`` and ``&errorvalue`` to describe it
(:ref:`section 6 <sec-pp-error219>`), whatever the value of
``&error``. A test driver can therefore tell that a test failed a
check, also when the check is in a procedure that the test
calls and only that procedure failed. ``errorclear()`` clears
the keywords before the next test:

.. code-block:: unicon

   $define __test__
   $define assert
   procedure positive(x)
      assert(x > 0)
      return
   end
   procedure test_sign()
      positive(-1)
      return
   end
   procedure main()
      errorclear()
      test_sign()
      if &errornumber = 219 then
         write("test_sign failed: ", &errorvalue)
   end

Output, for a file named ``sign.icn``::

   [sign.icn:4] assertion failed: x > 0 (-1 > 0)
   test_sign failed: x > 0 (-1 > 0)

   1 assertion failed:
   [sign.icn:4] assertion failed: x > 0 (-1 > 0)
   Traceback:
      main()
      test_sign() from line 13 in sign.icn
      positive(-1) from line 8 in sign.icn
      assert(x > 0) from line 4 in sign.icn

.. _sec-pp-assert-debug:

5.5 Debugging mode
------------------

In debugging mode a failed check raises run-time error 219 with
the condition text and the label. The program stops; the message
and a traceback are written to standard error, and the last line
of the traceback shows the ``assert`` call. The same program as
in :ref:`section 5.4 <sec-pp-assert-test>`, compiled with
``$define __debug__`` in place of ``$define __test__``, stops at
the first failed check:

::

   70
   [bank.icn:5] assertion failed: amount <= balance (130 <= 100), overdraft
   Traceback:
      main()
      withdraw(100,130) from line 10 in bank.icn
      assert(amount <= balance, "overdraft") from line 5 in bank.icn

:ref:`Section 6 <sec-pp-error219>` describes the error and its
conversion to failure with ``&error``.

.. _sec-pp-assert-release:

5.6 Release mode
----------------

With neither mode symbol defined, each call expands to ``()``,
the empty expression. Nothing is checked and the arguments are
not evaluated, so a program must not depend on a side effect of
a condition or a label. The arguments are not translated either,
so a condition that does not compile in the checked modes goes
unnoticed until a checked mode is used:

.. code-block:: unicon

   $define assert
   procedure main()
      local L
      L := []
      assert(put(L, 1))
      assert(*L = 5, "never checked")
      write(*L)
   end

Output::

   0

For the interpreter, the translator generates no code for a
``()`` that is followed by another expression in the same
expression list, which is the usual position of a statement; such
an ``assert`` costs nothing at run time. As the last expression of a ``{ }``
block, a ``()`` costs what an empty expression costs.

``assert`` is meant to be used as a statement. Where the value is
used, release mode can differ from the checked modes in one case:
``()`` as the only element of a list constructor adds no element,
so ``[assert(x)]`` is an empty list in release mode and a list of
one ``&null`` in the other modes.

.. _sec-pp-assert-names:

5.7 ``assert`` as a name in the program
---------------------------------------

Without ``$define assert`` (or ``-Dassert``), the preprocessor
does not touch the name ``assert``.

With it, every call ``assert(...)`` is the built-in, whatever the
program declares under that name. Two uses of the name are left
as written, so that code which declares or calls an ``assert``
method or procedure still compiles:

- the name in a ``procedure assert`` or ``method assert``
  heading;
- the name after a dot, as in ``obj.assert(x)``.

.. code-block:: unicon

   $define __test__
   $define assert
   class Checker(count)
      method assert(x)
         count +:= 1
         return x
      end
      method run()
         self.assert(1)
         assert(count = 2, "count")
      end
   end
   procedure main()
      Checker(0).run()
   end

Output, for a file named ``checker.icn``::

   [checker.icn:10] assertion failed: count = 2 (1 = 2), count

   1 assertion failed:
   [checker.icn:10] assertion failed: count = 2 (1 = 2), count
   Traceback:
      main()
      Checker_run(Checker_1) from line 14 in checker.icn
      assert(count = 2, "count") from line 10 in checker.icn

The name ``assert`` not followed by ``(`` is also left as
written, so a record or class field or a variable named
``assert`` keeps its name.

``__assert`` itself can be replaced. A function-like
``$define __assert(...)`` or an object-like
``$define __assert value`` takes the place of the built-in, and
``$undef __assert`` removes it. The built-in counts as defined,
so ``$ifdef __assert`` tells whether a program is preprocessed
with it.

.. _sec-pp-assert-iconc:

5.8 With the Unicon compiler
----------------------------

Programs compiled with ``unicon -C`` behave as described above.
Without debugging information, ``-fd``, a failed check in
debugging mode is reported as
``assertion failed: condition (values), label``, without ``[file:line]``
and without a traceback. In testing mode the message gives the
position either way, and without ``-fd`` the list at the end has
no tracebacks.

.. _sec-pp-error219:

6. Run-time error 219
=====================

Run-time error 219, ``assertion failed``, is raised by a failed
check in debugging mode and in testing mode. In testing mode the
error is recorded as described in
:ref:`Section 5.4 <sec-pp-assert-test>` and the ``assert`` call
fails, whatever the value of ``&error``; the keywords below are
set, and ``&errortext`` begins with ``[file:line]``. In debugging
mode the error is reported in its own format: the position and
the assertion on one line,

::

   [file:line] assertion failed: condition (values), label

followed by the traceback, whose last line is the call in the
form ``assert(condition, "label")``. The values and the label
are absent when there are none
(:ref:`section 5.3 <sec-pp-assert-check>`). The exit status is that of any
run-time error.

Like other run-time errors, error 219 is converted to failure of
the ``assert`` call when ``&error`` is not zero. The keywords
then hold:

.. list-table::
   :header-rows: 1

   * - Keyword
     - Value
   * - ``&errornumber``
     - ``219``
   * - ``&errortext``
     - ``assertion failed: condition (values), label``
   * - ``&errorvalue``
     - The string ``condition (values), label``

.. code-block:: unicon

   $define __debug__
   $define assert
   procedure main()
      local n
      n := 0
      &error := 1
      if assert(n > 0, "n must be positive") then
         write("passed")
      else
         write(&errornumber, ": ", &errortext)
   end

Output::

   219: assertion failed: n > 0 (0 > 0), n must be positive

A program may raise the error itself with ``runerr(219, value)``.
That is reported in the standard format of run-time errors, with
the error number, the text ``assertion failed`` and the offending
value.

.. _sec-pp-impl:

7. Implementation notes
=======================

**Interface.** The preprocessor is written in Unicon and linked
by the translator and by the standalone parser library.
``preprocessor(fname, predefined_syms, srcname)`` is a generator
that produces the output lines. ``fname`` is a file name,
``"_stdin.icn"`` for standard input, or a list of strings to be
read as the lines of a file. ``predefined_syms`` is a table of
symbols and values; ``predefs()`` builds the default table and
the translator adds the ``-D`` options to it. ``srcname``, if
given, is the file name to report in place of ``fname``. The
translator collects the generated lines and parses the result; a
preprocessor error stops it before parsing.

**Processing a line.** A line that starts with ``$`` and a
directive name, or with ``#line``, is a directive. In a compiled
region, any other line is processed in three steps:

1. Triple-quoted strings are rewritten into ordinary string
   literals, reading further lines as needed, so that their
   content is never scanned for comments or macros.
2. Comments, literals and identifiers are scanned, and each
   identifier is looked up as a function-like macro first and as
   an object-like macro second.
3. Each replacement is scanned again with the set of names being
   expanded, which stops recursion.

A function-like call adds input lines to the text being scanned
until the call closes. Lines for a call and for a ``$define``
continuation are read from the current file only. A line that
begins with a directive ends the call with an error and is read
again as a directive. Each argument is put in parentheses as it
replaces its parameter, unless it is empty, a single token or a
sequence of expressions.

**Line numbers.** The preprocessor emits one output line per
input line where it can, and a ``#line`` directive or blank lines
where the two would otherwise drift apart. A feature that reads
extra input lines or changes the number of output lines must keep
the input line and the output line in step; ``unicon -E`` shows
the result.

**The built-in assert.** ``__assert`` is a function-like macro
whose expansion is built from the text of its arguments: ``()``
in release mode, and in the checked modes

.. code-block:: unicon

   (if not (condition) then runerr(219, payload, label, ...) else &null)

followed in testing mode by ``fail`` after the ``runerr`` call.
The payload is a string constant. In debugging mode it is
``char(28)`` and the condition text. In testing mode it is
``char(29)``, the file name and line of the call, ``char(31)`` and
the condition text. Since the position is part of the text, the
report needs no line information at run time. Each argument after
the payload produces at most one value, so a ``runerr`` that
fails is not called again.

For a single comparison the condition becomes

.. code-block:: unicon

   not ((__assert_v := &null) & (__assert_v := [left, right]) &
        (__assert_v[1] op __assert_v[2]))

which evaluates and dereferences both operands as the comparison
does, and ``runerr`` also receives the operator, the comparison as
written and ``__assert_v``.

``runerr(219, ...)`` with a payload and further arguments builds
the report text: ``char(31)`` and the images of the two operands,
unless they read the same as the comparison, then ``char(30)`` and
the label, if it converts to a non-empty string. These
conversions are made in the run-time system, so a local variable
named ``image`` or ``string`` does not affect them. The error
handler recognizes the payload and writes the message described
in Section 6 in place of the usual report; a 219 without the
payload is reported as an ordinary run-time error. In testing mode
the handler records the message and the traceback, sets the error
keywords and makes ``runerr`` fail; the recorded failures are
written when the program ends. The traceback shows the ``runerr``
call as the ``assert`` call.

**Extending.** A new directive is a case of the directive
scanner; unless it must also run in regions that are not
compiled, it does nothing when the current region is skipped. A
new predefined symbol goes in ``predefs()``. A new source form
that is rewritten to plain Unicon is a step of text processing,
placed with regard to the order above and to the line accounting.

**Tests.** The tests are in ``tests/unicon``:
``triple_strings.icn``, ``macros*.icn`` and ``assert_*.icn``.

.. _sec-pp-related:

8. Related documents
====================

.. list-table::
   :header-rows: 1

   * - Document
     - Content
   * - *Programming with Unicon* :cite:`Jeffery:PwU`
     - Language reference, "Preprocessor": the directives and
       object-like macros.
   * - UTR #8 :cite:`Jeffery:UTR8`
     - The Unicon language reference; the same directive list.
   * - Implementation notes :cite:`Jeffery:IB-preproc`
     - "The Unicon Preprocessor": the generator interface, the
       include and conditional stacks, and string continuation.
   * - UTR #15 :cite:`Jeffery:UTR15`
     - How to write a Unicon Technical Report.

References
==========

.. bibliography:: utr24.bib
