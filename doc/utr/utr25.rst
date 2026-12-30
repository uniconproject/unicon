:title: Native Unicode Support in the Unicon Runtime
:author: Jafar Al-Gharaibeh
:author: Bruce Rennie
:trnumber: 25
:date: December 2026
:copyright: 2026, Jafar Al-Gharaibeh and Bruce Rennie
:abstract: A Unicon string is a byte sequence: subscripting, length,
   and concatenation operate on bytes. This report describes a
   native implementation that gives strings and csets a Unicode view
   of their UTF-8 bytes while preserving the memory layout and the
   cost of content that is pure ASCII. The approach -- tagging a
   string's existing descriptor rather than introducing a new
   allocated representation -- is the tagged-qualifier design. The
   report covers the bit-level representation, how literals and input
   become tagged, the language API, codepoint character sets, the
   treatment of malformed UTF-8, the operations that work in
   codepoints, examples, limits, and measurements against Unicon
   without the feature.
:keywords: Unicon, Unicode, UTF-8, strings, runtime, technical report.
:docclass: report

.. _sec-intro:

1. Introduction
===============

This report describes native Unicode support in the Unicon runtime:
how a string is tagged as Unicode text, how literals and input become
tagged, which operations then count codepoints, and what stays
byte-oriented. It is formatted as a Unicon Technical Report
:cite:`Jeffery:UTR15`. :ref:`Section 1.1 <sec-summary>` lists the
changes to the language, :ref:`section 8 <sec-examples>` collects
short programs by operation, :ref:`section 9 <sec-status>` lists what
each operation does on a tagged string, and
:ref:`section 10 <sec-perf>` records interpreter timings.

.. _sec-summary:

1.1 Summary of language changes
-------------------------------

The feature is optional and off by default. The changes below apply
to a build configured with ``--enable-unicode``, on 64-bit or 32-bit
words. A build without the switch has only the entries marked *every
build*: the other functions do not exist, ``i`` is not a mode letter
(run-time error 209), ``unicode=`` is not an attribute (error 1309),
and strings and csets are bytes.

New functions:

.. list-table::
   :header-rows: 1

   * - Function
     - Description
   * - ``unicode(s)``
     - The text view of ``s``: the same bytes, tagged when they hold a
       multi-byte character, so ``*`` and ``[]`` count codepoints. On a
       cset, the same members as codepoints
       (:ref:`section 7 <sec-api>`).
   * - ``bytes(s)``
     - The byte view of ``s``: the same bytes untagged, so ``*`` and
       ``[]`` count bytes. On a cset, the same members as bytes.
       *Every build*: without the feature it returns ``s`` converted
       as ``string()`` does, or the cset it was given.
   * - ``uchar(i)``
     - The one-character string of codepoint ``i``, encoded as UTF-8
       (:ref:`section 4 <sec-uchar>`).
   * - ``uord(s)``
     - The codepoint of the one character in ``s``.

Changed functions:

.. list-table::
   :header-rows: 1

   * - Function
     - Change
   * - ``open()``
     - The mode letter ``i``: what is read from the file, pipe, socket
       or messaging connection is tagged
       (:ref:`section 6.2 <sec-io-mode>`).
   * - ``Attrib()``
     - The attribute ``unicode=``: ``Attrib(f, "unicode=yes")`` and
       ``"unicode=no"`` turn tagged reads on or off for a file that is
       already open, ``&input`` included
       (:ref:`section 6.3 <sec-io-attrib>`).
   * - ``read()``, ``reads()``, ``ready()``, ``receive()``
     - On a file in mode ``i`` the result is tagged when it holds a
       multi-byte character; for ``receive()``, the ``msg`` field.
   * - ``cset()``
     - A tagged string gives a cset of codepoints, with members above
       255 (:ref:`section 7.3 <sec-csets>`).
   * - String and scanning functions
     - On a tagged string, positions and lengths are in characters;
       the list is below.

``char()`` and ``ord()`` are unchanged and stay byte-oriented, and
``type()`` is ``"string"`` for both views of a string.

Other changes:

- **Library package** ``unicode``: character sets for each supported
  language, for the Unicode general categories and for each emoji
  group, ``number()`` for decimal digits of any script, case mapping
  per language, and grapheme scanning with ``grapheme()``,
  ``graphemes()`` and ``glen()`` (:ref:`section 7.5 <sec-package>`).
- **Translator option** ``-b`` for ``unicon``, ``icont`` and
  ``iconc``: literals stay bytes
  (:ref:`section 3.2 <sec-bytelits>`). *Every build*; it changes
  nothing without the feature.
- **Keywords**: there are no new keywords. ``&features`` generates
  ``"Unicode"``, and ``&pos`` counts characters when ``&subject`` is
  tagged.
- **Predefined symbol**: the preprocessor defines ``_UNICODE``.
- **Syntax**: there are no new operators. A regular expression
  literal may hold characters outside ASCII
  (:ref:`section 9.2 <sec-op-scan>`). A string
  literal that holds a non-ASCII byte is tagged. A cset literal that
  holds a well-formed multi-byte UTF-8 sequence is a codepoint cset
  and can have members above 255; any other cset literal is a byte
  cset (:ref:`section 3 <sec-promo>`,
  :ref:`section 7.3 <sec-csets>`).

A string is text only when it is *tagged*, and a string becomes
tagged in four ways:

- A string literal that holds a non-ASCII byte is tagged by the
  translator (:ref:`section 3 <sec-promo>`).
- ``unicode(s)`` tags a value on demand
  (:ref:`section 7 <sec-api>`).
- ``uchar(i)`` returns a tagged character for a codepoint above 127
  (:ref:`section 4 <sec-uchar>`).
- A file, pipe or socket opened with mode ``i``, or switched with
  ``Attrib(f, "unicode=yes")``, tags what is read from it
  (:ref:`section 6 <sec-io>`).

The operations listed below keep the view: a result of theirs that
holds a multi-byte character is tagged. Everything else stays a byte
string until the program asks: a read without ``i``, program
arguments, environment variables, and what ``char()`` builds.

Operations that count characters on a tagged string, with positions
in codepoints (:ref:`section 9 <sec-status>`):

- ``*s``, ``s[i]``, ``s[i:j]``, ``s[i+:n]``, ``!s``, ``?s``, and
  assignment to a subscript or section;
- ``||``, ``reverse``, ``repl``, ``left``, ``right``, ``center``,
  ``trim``, ``map``, ``detab`` and ``entab``;
- scanning: ``&pos``, ``move``, ``tab``, ``pos``, ``many``, ``any``,
  ``upto``, ``bal``, ``find``, ``match`` and ``=s``;
- csets: ``cset(s)``, ``++``, ``--``, ``**``, ``~`` and ``*c``, with
  members above 255 (:ref:`section 7.3 <sec-csets>`);
- patterns: ``Len``, ``Pos``, ``Rpos``, ``Tab``, ``Rtab``, ``Any``,
  ``NotAny``, ``Span``, ``Nspan``, ``Break``, ``Breakx``, ``Arb``,
  ``Bal``, the cursor assignment ``.>``, the results of ``=p``,
  ``??``, ``->`` and ``=>``, and regular expression literals.

Comparison and sorting order strings by codepoint, which is their
UTF-8 byte order, in both views.

.. _sec-existing:

1.2 Existing programs
---------------------

In a build without ``--enable-unicode`` nothing changes. In a Unicode
build a program whose strings are all ASCII has no tagged strings and
runs as it does without the feature. A program behaves differently
only where it has a tagged string:

- A string literal with a non-ASCII byte is text: ``*"café"`` is 4,
  not 5. A source file that steps through such literals by byte is
  translated with ``-b`` (:ref:`section 3.2 <sec-bytelits>`).
- A literal of binary data written with escapes above ``\x7f`` is
  tagged, and a string it is concatenated into is counted by
  character. ``bytes()`` or ``-b`` gives the byte view.
- A cset literal that holds UTF-8 has one member for each character,
  not one for each byte (:ref:`section 7.3 <sec-csets>`).
- ``ord(s[i])`` is error 205 when the character is multi-byte;
  ``uord()`` gives its codepoint.
- Data read without ``i``, program arguments, environment variables
  and strings built with ``char()`` stay bytes.

Library procedures that are defined on bytes take the byte view of a
tagged argument (:ref:`section 9.6 <sec-limits>`). Icode is not
interchangeable between the two builds
(:ref:`section 3.1 <sec-compile>`).

.. _sec-term:

1.3 Terminology: Unicode vs. UTF-8
----------------------------------

The two words are not interchangeable here.

**Unicode** is the language-facing idea: codepoints, text semantics,
and the feature itself (``&features`` reports ``Unicode``;
``_UNICODE``; ``UniconUnicode``; ``unicode()``, ``uchar()``,
``uord()``; ``*`` / ``s[i]`` on a tagged string). ``unicode(s)`` means
"treat these bytes as Unicode text," not "encode as Unicode."

**UTF-8** is the encoding of the payload :cite:`Unicode:Standard`:
the bytes in string space, ``open()`` ``i``-mode decoding, lead-byte
width scans, and well-formedness. ASCII is a subset of UTF-8; a plain
(untagged) string is a byte string.

The runtime names the tag ``F_UniQual`` / ``IsUniQual``. The class
library ``UTF8``/``UTF8Set`` is a separate, byte-walking encoding
layer. Native support is the Unicode view of those same bytes.

.. _sec-scope:

1.4 Scope: codepoints, not graphemes or glyphs
----------------------------------------------

A character of a tagged string is one Unicode codepoint. ``*s``
counts codepoints, ``s[i]`` is one codepoint, and a cset member is a
codepoint. The runtime does not go further than that:

- **Graphemes.** What a reader sees as one character can be several
  codepoints: a base letter followed by combining marks, or an emoji
  sequence. The runtime does not group them. ``"e" || uchar(16r301)``
  is two characters and is not equal to the one-character ``"é"``;
  there is no normalization. A program that needs user-perceived
  characters scans for them with ``grapheme()`` from the ``unicode``
  package (:ref:`section 7.5 <sec-package>`), or with its own
  scanning expression over codepoint csets
  (:ref:`section 8.8 <sec-ex-grapheme>`).
- **Case and collation.** ``map(s)`` with its default arguments maps
  the ASCII letters only; the ``unicode`` package's ``upper()`` and
  ``lower()`` map the letters of a language
  (:ref:`section 7.5 <sec-package>`). Comparison and ``sort`` order
  strings by codepoint, which is also their UTF-8 byte order; there is
  no locale-sensitive collation.
- **Display.** Output functions write the bytes of a string
  unchanged. How those bytes look -- the glyphs, right-to-left
  layout, the width of a wide or combining character -- is decided by
  the terminal, the editor, or the font that shows them. Fonts and
  text drawing in the graphics facilities are outside this design.
  ``detab``, ``entab``, ``left``, ``right`` and ``center`` count one
  column per codepoint.

.. _sec-design:

2. Design principle and representation
======================================

Unicon strings are qualifiers: a two-word descriptor consisting of a
length word (``dword``) and a pointer into string space
(``vword.sptr``). There is no allocated block and no indirection
beyond the pointer itself. Plain string operations are cheap because
of that layout, and ASCII content must keep that cost: the same memory
layout, the same macros, and the same execution speed.

The tag reuses bits already present in the descriptor's length word
rather than introducing a new block type. A 64-bit word has far more
range than any realistic string length needs, so unused high bits can
hold extra state without changing the descriptor's size or a plain
string's representation. A 32-bit word has one bit to spare, which is
enough for the tag.

.. _sec-bits:

2.1 Bit layout
--------------

The layout below applies when the runtime is compiled with
``UniconUnicode`` defined (``./configure --enable-unicode``). Without
it the length word is the byte length and nothing else.

On 64-bit words (``WordBits == 64``), by default:

.. code-block:: text

   bits 60-63   0              (the flags of other values, F_Nqual first)
   bit 59       F_UniQual      (this string is UTF-8-tagged)
   bits 32-58   cp_count       (27 bits, cached codepoint count)
   bits 0-31    byte length    (32 bits, ~4.3 GB maximum)

Bits 60 to 63 are the flags that mark a descriptor as something other
than a string (``F_Nqual``), a variable (``F_Var``), a typed value or a
pointer. They are 0 in every string, tagged or not, and bit 59 is 0 in
every other value. The test for a variable and the test for a tagged
string therefore look at one bit each, whatever the descriptor holds.

The count field holds the string's *codepoint count*, so ``*s`` is
constant-time; zero means that no count is cached. A count answers
every size query, and there is no cheaper way to know how many
codepoints a string has, so the spare bits go to it. The other thing
worth remembering about a string, the byte offset of the codepoint
last looked up, is kept outside the descriptor, one per thread
(:ref:`section 9.5 <sec-poscache>`).

Byte length keeps a full 32 bits. Unlike the codepoint count, it has
no fallback: Unicon strings are not null-terminated, so if the true
length does not fit, there is nothing to recover it from. The
codepoint count can always be recomputed by walking the string, so it
takes the bits that remain. A count too big for its field is not
stored, and the string is walked when its count is needed; with the
default layout that takes a string of more than 2^27-1 codepoints.

The byte length field sets the maximum string length (``MaxStrLen``)
of the build: ``||`` and the functions that check the maximum
(``repl``, ``left``, ``right``, ``center``, ``string(a, b, ...)``)
raise run-time error 306 past it, which error conversion (``&error``)
can turn into failure. Any other operation whose result would be
longer terminates the program with error 306; no length is truncated.

The split between the two fields is one compile-time number,
``UqLenBits``, the bits kept for the byte length. It is 32 by default
and can be set from 32 to 59 in the C flags given to ``configure``
(``./configure --enable-unicode CFLAGS="-O2 -DUqLenBits=36"``). The
masks follow from it:

.. code-block:: text

   bits 60 to 63            0
   bit 59                   F_UniQual
   bits UqLenBits to 58     cp_count      (59 - UqLenBits bits)
   bits 0 to UqLenBits-1    byte length   (2^UqLenBits - 1 maximum)

A larger ``UqLenBits`` allows longer strings and leaves fewer bits for
the count: 36 gives strings up to 64 GB and counts up to 2^23-1. At 59
there is no count field at all. A string whose count does not fit, or
has no field to go in, is walked when its count is needed; the
position cache remembers the count of the last such string, so a loop
over one long string still counts it once.

On 32-bit words the qualifier has one flag bit, ``F_Nqual``, and a
31-bit length. The tag takes the next bit and there is no count field:

.. code-block:: text

   bit 31       F_Nqual
   bit 30       F_UniQual
   bits 0-29    byte length

``MaxStrLen`` on 32-bit words is 2^27-1 with or without the feature,
so the tag bit costs no string length. Every count is walked, with the
position cache as above. ``UqLenBits`` does not apply.

Here ``F_UniQual`` is the bit ``F_Var`` uses in a non-qualifier.
``F_Nqual`` tells the two apart, so on 32-bit words the test for a
variable checks both bits.

.. _sec-macros:

2.2 Core macros
---------------

The descriptor macros, in ``src/h/rmacros.h``:

.. code-block:: c

   StrLen(q)         /* byte length, masked to exclude tag/count bits */
   SetStrLen(q,n)    /* sets the byte length and clears tag and count
                        (section 2.3) */
   MakeStr(s,n,dp)   /* StrLoc(*dp) = s; SetStrLen(*dp, n) -- fills a
                        fresh string descriptor */
   IsUniQual(d)      /* tests the UTF-8 tag */
   SetUniQual(d)     /* sets the UTF-8 tag */
   CpCount(q)        /* reads the cached codepoint count, or the sentinel
                        value 0 if none is cached */
   SetCpCount(q,n)   /* sets the cached codepoint count; a count too big
                        for the field is not stored */
   UqPosLen(d)       /* length in position units: codepoints if tagged,
                        bytes otherwise */

``MakeStr`` is the way to fill a new string descriptor: it sets the
pointer and then the length in one step, so call sites share one
order. ``AsgnCStr`` is the C-string specialization of the same
pattern.

Shared helpers implement the UTF-8 walk used throughout the runtime:

.. code-block:: c

   uq_lead_width(b)              /* width in bytes that lead byte b
                                    announces */
   uq_char_width(p, avail)       /* width of the character at p, with
                                    avail bytes left in the string */
   uq_scan(bytes, len, &ncps)    /* scans a byte range once; returns
                                    whether any multi-byte character was
                                    found, and the total codepoint count */
   uq_seek_cp(bytes, len, target_cp)
                                 /* returns the byte offset at which
                                    codepoint index target_cp begins */

Every codepoint walk takes its step from ``uq_char_width``, which
never returns a width that runs past the end of the string and treats
any byte that does not start a complete sequence as a character of one
byte. The walk therefore cannot fail and cannot read outside the
string; :ref:`section 7.4 <sec-malformed>` gives the rules as a
program sees them. Input uses the same scan through
``UqMaybeTagRead(s, status)``, which tags a just-read string when the
file was opened with mode ``i`` or switched to it
(:ref:`section 6 <sec-io>`).

.. _sec-strlen:

2.3 ``StrLen`` masking and ``SetStrLen`` overwrite semantics
------------------------------------------------------------

``StrLen`` unconditionally masks out the tag and count bits before
returning a byte length. This has to be unconditional rather than
applied only where Unicode-awareness is expected, because a tagged
string can reach any code path that handles strings generically --
``write()``, list and table operations, anything treating a string as
an opaque byte sequence -- and any of those reading the raw, unmasked
word would compute an incorrect length. ``StrLen`` is therefore not
assignable: every store of a length goes through ``SetStrLen``,
``MakeStr`` or ``AsgnCStr``.

``SetStrLen`` overwrites the whole length word rather than clearing
only the length bits and preserving tag and count. Most call sites
are filling a fresh descriptor -- a stack local, an uninitialized
table slot -- whose prior bits are garbage, not a previous string.
Preserving them would leak that garbage into the tag and count.
A full overwrite (with the incoming length masked so an oversized
value cannot bleed into the count field) always produces a
deterministic, untagged result, which is what nearly every call site
needs.

The consequence is that any code that both sets a length and applies
a tag must do so in order: ``SetStrLen`` (or ``MakeStr``, which ends
in ``SetStrLen``), then ``SetUniQual``, then ``SetCpCount`` if
applicable. Reversing this order silently loses the tag.
Concatenation (:ref:`section 5 <sec-concat>`) is the usual place this
matters: the result's length is set first, and the tag is decided
afterwards, even where the result began as a copy of a tagged operand.

This discipline does not depend on Unicode. In a build without the
feature ``StrLen`` is the length word itself and ``SetStrLen`` is a
plain store, so ``SetStrLen`` and ``MakeStr`` compile to the
assignments they replace and no behavior changes. What they add is a
single place where a string length is written, which is what any
representation that keeps state in the length word needs; the tag
bits are the first use of it.

.. _sec-ifdef:

2.4 Macros and conditional compilation
--------------------------------------

The runtime source separates the two builds in two ways, and which
one a piece of code uses follows one rule.

Macros that generic string code needs are defined in both builds:
``StrLen``, ``SetStrLen``, ``MakeStr``, ``AsgnCStr``, ``IsUniQual``,
``UqPosLen`` and ``UqMaybeTagRead``. Without the feature
``IsUniQual`` is the constant 0, ``UqPosLen`` is ``StrLen`` and
``UqMaybeTagRead`` is empty. Code that only reads or writes a length,
asks for a length in position units, or returns a string it has just
read uses these macros with no ``#ifdef``, and is the same source in
both builds.

Everything that knows about UTF-8 exists only inside
``#ifdef UniconUnicode``: ``SetUniQual``, the count macros, the
``uq_`` helpers, the codepoint ranges of a cset, the position cache,
``unicode()``, ``uchar()``, ``uord()``, the body of ``bytes()``, and
the tagged branch of each operation (typically
``if (IsUniQual(s)) { ... }`` ahead of the byte code), so the build
without the feature contains none of that code.
:ref:`Section 10.2 <sec-ascii-bench>`
measures what remains in the path of an untagged string when the
feature is compiled in.

.. _sec-promo:

3. Literals
===========

A string literal's bytes are fixed at compile time. The translator,
``icont`` or ``iconc``, examines the literal once, after its escapes
are resolved, and records the result in the program, so the runtime
never scans a literal to decide whether it is text.

A string literal is tagged when it holds any byte above 127. A typed
``"é"``, ``"\xc3\xa9"`` and ``"\303\251"`` are the same two bytes and
the same tagged string. The test is for a non-ASCII byte, not for
well-formed UTF-8, so ``"\xff"`` and ``"\243"`` are tagged too. Such
a literal has no multi-byte character, and ``*`` and subscripting
give what they give for bytes; what the tag changes is what the
literal is joined with, since ``||`` gives a tagged result when either
operand is tagged: ``"\xc3" || "\xa9"`` is one character. A program
that assembles binary data from escaped literals and counts its bytes
applies ``bytes()`` to the result or is translated with ``-b``
(:ref:`section 3.2 <sec-bytelits>`).

Cset literals are covered in :ref:`section 7.3 <sec-csets>`.

.. _sec-compile:

3.1 Compile-time tagging
------------------------

The translator marks a literal that holds a non-ASCII byte with a
literal flag, ``F_UniQualLit``, next to the flags that say whether a
literal is an integer, real, string or cset. The flag travels through
the ``.u`` intermediate files the way those flags do, with no change
to the format. When the linker emits the instruction that pushes a
flagged string literal, it sets ``F_UniQual`` in the instruction's
length operand. The interpreter loads that word as the descriptor's
length word, so the tag is already there the first time the literal
is used.

The length operand is a full word, so the linker function that emits
it takes a word-sized length. The literal's length in the symbol
table and in the ``.u`` files stays an ``int``; the tag is added only
as the operand is written.

The compiled program carries the tag but not the codepoint count. The
interpreter fills the count in: the first time a tagged literal is
pushed, it counts the literal's codepoints and writes the count into
the instruction's length word, in the same step that rewrites the
instruction to its resolved form (``Op_Str`` to ``Op_Astr``). Every
later push of that literal carries the count, and so do strings built
from it, such as ``repl()`` of it. Untagged literals are not scanned,
so ASCII-only programs pay nothing. Where there is no count field
(32-bit words, or ``UqLenBits`` of 59), or the count does not fit,
this step is skipped and the count is walked when it is needed.

``iconc`` applies the same rules to string and cset literals and
writes the result into the C code it generates. A tagged string
literal is initialized with ``F_UniQual`` and its codepoint count in
its length word, and a tagged cset literal is a static block in the
tagged layout of :ref:`section 7.3 <sec-csets>`, so a compiled
program does no work at run time to tag a literal.

Icode from a Unicode build carries tagged length words and a
different cset block layout (:ref:`section 7.3 <sec-csets>`), so it
has its own icode version. An interpreter built with the feature runs
only icode translated by a Unicode build, and an interpreter built
without it refuses that icode; programs are retranslated when moving
between the two.

.. _sec-bytelits:

3.2 Byte literals: ``-b``
-------------------------

``icont -b`` and ``iconc -b``, and ``unicon -b``, which passes it on
to either, turn literal tagging off for the files they translate.
Every string literal stays a byte string and every cset literal a
byte cset, exactly as in a build without the feature. ``icont``
records the choice with each literal in the ``.u`` file, so a file
translated with ``-b`` keeps byte literals when it is linked with
files that were not. ``iconc`` translates the whole program at once,
so its ``-b`` applies to every file. Strings read in ``i`` mode and
the results of ``unicode()`` and ``uchar()`` are still tagged.

``-b`` suits a source file written for byte strings: one that holds
UTF-8 literals and steps through them with byte positions, or one
whose literals are binary data.

.. _sec-uchar:

4. ``uchar()`` and ``uord()``: Unicode-aware character conversion
=================================================================

Unicon's ``char()`` and ``ord()`` functions convert between an integer
ordinal and a single-character string. Both are strictly
byte-oriented: ``char(i)`` accepts only ``0 <= i <= 255`` and produces
a single-byte, untagged string; ``ord(s)`` accepts only a string of
exactly one byte. They stay that way. Existing code depends on byte
behavior for purposes unrelated to Unicode text -- base-256 encodings
and lookup tables indexed by raw byte value among them.

Two functions provide the Unicode-aware equivalents:

- ``uchar(i)`` accepts any Unicode scalar value
  (``0 <= i <= 0x10FFFF``, excluding the surrogate range
  ``0xD800``-``0xDFFF``) and returns its UTF-8 encoding as a string,
  tagged, with a count of one, when the encoding is multi-byte
  (``i > 127``). Any other integer is error 205.
- ``uord(s)`` returns the codepoint of a string that consists of
  exactly one well-formed UTF-8 character -- correct length for its
  lead byte, correctly formed continuation bytes, no overlong
  encoding, no surrogate, nothing above U+10FFFF. It looks at the
  bytes, so it gives the same answer for a tagged and an untagged
  argument. Unlike the lenient walk used everywhere else
  (:ref:`section 7.4 <sec-malformed>`), ``uord()`` is strict: an empty
  string, more than one character, or a malformed sequence is error
  205, the convention ``ord()`` uses for its own precondition.

``uord(uchar(i)) = i`` holds across the Basic Multilingual Plane and
the supplementary planes, including four-byte-encoded codepoints.

.. _sec-concat:

5. Concatenation
================

The ``||`` operator has several internal paths, corresponding to
different memory-layout optimizations (no copy when the operands are
already adjacent in string space, in-place extension when the left
operand ends the string region or the room kept after a long result,
and a general copying path otherwise). Every path sets the result's
tag and count the same way, after the result's length
(:ref:`section 2.3 <sec-strlen>`), and ``string(a, b, ...)`` follows
the same rule for each argument it appends:

- The result is tagged if either operand is tagged.
- The result's count is the sum of the two sides' counts when both
  are known. A tagged operand contributes its cached count. Any other
  side has no known count -- an untagged operand is not necessarily
  ASCII, since ``char()`` bytes and reads without ``i`` can hold UTF-8
  that the tagged result counts by codepoint -- and is walked if it is
  at most ``UqConcatScanMax`` bytes (4096).
- If the right operand starts with a continuation byte, it may
  complete a sequence cut short at the end of the left one, so the
  counts do not add up and the result is left uncounted.
- A result whose count is not known is left uncounted rather than
  guessed, and its count is walked when it is next needed.

When neither operand is tagged the result is untagged and none of
this runs. The combined byte length must fit the byte length field;
past it ``||`` raises error 306.

.. _sec-io:

6. Input: files and sockets
===========================

Data arriving through ``read()``, ``reads()``, and the equivalent
socket operations is not scanned or tagged automatically, regardless
of content: a read copies bytes, and a program that reads ASCII or
binary data pays nothing for the feature.

An untagged string is a byte string whatever its bytes are. A program
that reads UTF-8 and applies ``*``, subscripting or scanning without
tagging it sees byte-oriented results. No data is lost or changed,
and the view becomes Unicode when the program asks for it in one of
two ways: ``unicode()`` on a value, or the mode of the file it is read
from.

.. _sec-io-unicode:

6.1 ``unicode(s)``
------------------

``unicode(s)`` tags a value on demand (:ref:`section 7 <sec-api>`).
It is the way to tag data from a source that does not tag its reads:
``unicode(read())``.

.. _sec-io-mode:

6.2 The ``open()`` mode letter ``i``
------------------------------------

``open(name, "ri")`` opens a file whose reads are text: ``read()``,
``reads()``, and the lines ``!f`` generates return a tagged string,
with its count, whenever what was read holds a multi-byte sequence,
and an untagged one otherwise. The letter sets one file-status flag,
``Fs_Unicode``, and each read tests it on the string it is about to
return. It has no effect on output: ``write()`` and ``writes()`` put
out a string's bytes whether or not it is tagged.

The letter is ``i``, for international text. It combines with the
other letters in any order and either case, as they do.

``i`` is accepted for:

- ordinary files, including compressed files (``z``) and directories,
  whose entry names are tagged the same way;
- pipes, reading or writing (``p``);
- sockets, connecting or listening, TCP or UDP (``n``, ``nl``,
  ``nu``); a connection upgraded to TLS with ``open(f, "e")``
  keeps ``i``;
- messaging connections (``m``).

It is refused with error 209, like any letter that does not apply to
the kind of file, for pseudo-terminals (``prw``), DBM databases
(``d``), whose values are byte strings, SSH channels and SFTP files
(``h``) :cite:`AlGharaibeh:UTR26`, and cryptographic handles and
transforms (``e``). Data from those is tagged with ``unicode()``.

On a file opened with ``i``, ``ready()`` tags what it returns the way a
read does, and so does ``receive()`` for the ``msg`` field of the
message it returns.

Each read is tagged on its own bytes. ``read()`` returns whole lines,
so a line of UTF-8 is whole characters. ``reads(f, n)`` reads ``n``
bytes, not ``n`` characters, and can stop inside a character; the
bytes of the cut character are then single-byte characters in each
piece (:ref:`section 7.4 <sec-malformed>`), and a piece with no
complete multi-byte sequence is untagged. A program that reads in
fixed-size pieces joins them and applies ``unicode()`` to the whole.

There is no global default: a file opened without ``i`` reads bytes
until a program turns tagging on with ``Attrib()``
(:ref:`section 6.3 <sec-io-attrib>`).

Strings passed to C through ``loadfunc()`` prototypes and ``$C``
:cite:`AlGharaibeh:UTR31` are passed as their bytes, tagged or not.
Strings that come back from C, as a result or in a field of a structure
that C filled, are byte strings; ``unicode()`` tags them. A string
field of a record passed to C by pointer keeps its descriptor, and its
tag, when C left its bytes unchanged. A C function with the descriptor
interface, ``int f(int argc, descriptor argv[])``, receives a tagged
string argument as a byte string of its byte length.

.. _sec-io-attrib:

6.3 Changing the mode of an open file
-------------------------------------

``Attrib(f, "unicode=yes")`` sets the same flag as ``i`` on a file
that is already open, and ``Attrib(f, "unicode=no")`` clears it. Each
produces the value it assigned. The change applies to reads made after
it, the next line of a ``!f`` in progress included; strings read
before it keep the view they were returned with. It is how a program tags the standard files, which the runtime opens:

.. code-block:: unicon

   Attrib(&input, "unicode=yes")
   s := read()           # a tagged line when it holds a multi-byte character

``unicode=`` is accepted for the kinds of file that accept ``i``:
ordinary and compressed files, directories, pipes, sockets and
messaging connections. The standard files are among them. It is error
174 for every other kind of file -- a pseudo-terminal, a DBM or SQL
database, an SSH channel or SFTP file, a cryptographic handle or
transform, a graphics window, a voice session -- and for a closed
file. A value other than
``yes`` or ``no`` is error 205. It combines with ``binary=`` in one
call, and on a socket with the socket attributes, where it is applied
only when the other attributes of the call succeed. Like ``binary=``, it
has no query form. In a build without Unicode the attribute does not
exist and is error 1309.

.. _sec-api:

7. Language API: views, conversion, and tests
=============================================

``type()`` is ``"string"`` for both views. There is no ``"unicode"``
type, and a tagged value is accepted wherever a string is.

``unicode(s)`` is the text view: ``*`` and ``[]`` are codepoints. An
untagged ``s`` is scanned once; if it holds a multi-byte sequence the
result is tagged and its codepoint count cached, and otherwise ``s``
is returned unchanged. A tagged ``s`` with no cached count gets one.
``bytes(s)`` is its inverse, the byte view: the same UTF-8 bytes with
the tag cleared, with no allocation, so ``*`` and ``[]`` mean bytes.
Both convert their argument as ``string()`` does, so ``bytes(2026)``
is ``"2026"``, and both accept a cset
(:ref:`section 7.3 <sec-csets>`). ``unicode()`` exists only in a
Unicode build; ``bytes()`` exists in every build, so code that needs
the byte view calls it without testing for the feature.

Neither function changes its argument. Strings are immutable, and the
tag belongs to the descriptor, not to the bytes: ``unicode(s)`` and
``bytes(s)`` each return a new descriptor for the same bytes, and the
variable ``s`` keeps the view it had.

.. code-block:: unicon

   s := bytes("مرحبا")    # untagged: *s = 10
   x := unicode(s)        # tagged: *x = 5, *s is still 10
   y := bytes(x)          # untagged: *y = 10, *x is still 5

All three refer to the same ten bytes.

``unicode()``, literal tagging and mode ``i`` never tag a string of
pure ASCII: ``unicode("hello")`` returns its argument, and on ASCII
``*s``, ``s[i]``, and scanning already match the text view. A
section of a tagged string that is all ASCII is untagged as well. An
ASCII string carries the tag only when an operation that propagates
it produced one: ``s[4] := "e"`` on a tagged ``"café"`` leaves ``s``
tagged (:ref:`section 9.1 <sec-op-subscript>`). The two views of an
ASCII string are identical, so that tag changes no result.

Library code that walks the bytes of what it is given, such as the
JSON and YAML writers in ``uni/lib``, calls ``bytes()`` on it. It
reaches the builtin as ``proc("bytes", 0)``, so a program's own
procedure named ``bytes`` does not replace it.

``image()`` writes a non-ASCII character as the ``\x`` escapes of its
bytes, in both views. ``integer()``, ``real()`` and ``numeric()`` read
ASCII digits only; ``number()`` in the ``unicode`` package reads the
digits of other scripts (:ref:`section 7.5 <sec-package>`). Strings
that the system supplies, such as the program's arguments and the
result of ``getenv()``, are byte strings, and ``unicode()`` tags them.

.. _sec-string:

7.1 ``string()`` keeps the view
-------------------------------

``string(x)`` converts to string or fails. On a string it is
identity, including the tag. ``string(a, b, ...)`` concatenates and
keeps the tag, the same as ``||``. ``s := string(x) | fail`` is the
usual coercion in the Unicon library and in programs, and it leaves
``*`` and ``[]`` counting characters on ``"café"``.

The two conversions are named for the view they give: ``unicode(s)``
reads ``s`` as text and ``bytes(s)`` reads it as bytes.

.. _sec-tests:

7.2 Content test vs. tag test
-----------------------------

A string has two independent properties: whether its payload contains
multi-byte UTF-8, and whether this descriptor is currently tagged.
Untagged café bytes from a file and a tagged café literal have the
same bytes; only the tag differs.

.. list-table::
   :header-rows: 1

   * - ``s``
     - ``*unicode(s)``
     - ``*bytes(s)``
     - multi-byte content?
     - tagged?
   * - ``"hello"``
     - 5
     - 5
     - no
     - no
   * - ``"café"`` (literal)
     - 4
     - 5
     - yes
     - yes
   * - café bytes, read without ``i``
     - 4
     - 5
     - yes
     - no

The content question has a derived form that works in either view:
``*unicode(s) ~= *bytes(s)`` succeeds exactly when ``s`` holds a
multi-byte character. The last two rows answer it alike and differ
only in the tag. A test of the tag itself has no derived form and is
not provided: a program that wants the text view assigns
``unicode(s)``, and one that wants bytes assigns ``bytes(s)``,
whichever view ``s`` arrived in.

.. _sec-csets:

7.3 Character sets
------------------

A cset in the Unicode build holds codepoints, not only bytes. The
block keeps the 256-bit bitmap for 0-255 and adds its own size, a tag,
and a sorted list of codepoint ranges for members above 255. The
ranges are disjoint and never adjacent, so a set of members has
exactly one form. Only a tagged cset has ranges, and their number
follows from the size of the block, so a byte cset is the bitmap and
one word more than in a build without the feature: 56 bytes instead of
48 on 64-bit words. The block has no pointers, so the collector only
needs its size, which it reads from the block the way it does for a
large integer.

The tag (``Cs_Uni``) decides how a cset is presented, not what it
contains. An untagged cset presents its bitmap as bytes, as a cset
does in a build without the feature. A tagged cset presents all its
members in ascending codepoint order as UTF-8: ``*c`` counts them, and
``!c``, ``?c``, ``c[i]``, ``string(c)``, and ``image(c)`` go by
character. Converting a tagged cset gives a string that is tagged if
any member is above 127. A
tagged cset that holds more than half of all codepoints images as the
complement of its non-members, ``~unicode('...')``, which evaluates
back to the same cset.

A cset becomes tagged in five ways:

- ``cset(s)``, or any implicit conversion, of a tagged string that
  holds at least one well-formed multi-byte UTF-8 sequence. Each
  character becomes a member; a byte that belongs to no well-formed
  sequence becomes the member with its byte value
  (:ref:`section 7.4 <sec-malformed>`). A tagged string whose only
  high bytes are of that kind, such as the event codes in
  ``evdefs.icn`` (``"\243"``), gives a byte cset.
- A cset literal that holds at least one well-formed multi-byte UTF-8
  sequence, decoded by the translator the same way. Any other literal is a
  byte cset. Since the decision is made on the bytes,
  ``'\xc3\xa9'`` written with escapes reads the same as a typed
  ``'é'``. A file translated with ``-b`` has only byte cset
  literals (:ref:`section 3.2 <sec-bytelits>`).
- ``unicode(c)``, which returns the tagged view of the same members.
  ``bytes(c)`` is its inverse, the untagged view of the same members.
  An untagged cset is a byte cset, so ``bytes(c)`` is run-time error
  205 when ``c`` has a member above 255. Whenever it succeeds,
  ``unicode(bytes(c)) === c``.
- ``++``, ``**``, and ``--``, whose result is tagged if either operand
  is. They combine the bitmaps word by word and merge the range lists.
- ``~c`` of a tagged cset, which holds every codepoint from 0 to
  U+10FFFF that ``c`` lacks and stays tagged.

The complement follows the tag. ``~`` of an untagged cset is the
256-character complement, and ``&cset`` is unchanged, so
existing programs see no difference. ``~' '`` therefore has 255
members and matches no character above 255 on tagged text, while
``~unicode(' ')`` has 1,114,111 and matches every character but a
space.

Membership depends on the subject, not on the cset's tag. On an
untagged string every byte is tested in the bitmap, so a
byte cset built from UTF-8 bytes still matches those bytes. On a
tagged string every character is tested once: a one-byte character by
its byte value; a multi-byte character by its codepoint, in the bitmap
below 256 and in the ranges above. The bitmap therefore has a Latin-1
view on tagged text: bit E9 is ``é``, as ``char(233)`` and
``uord("é")`` already say. ``any``, ``upto``, ``many``, ``bal``,
``trim``, and ``member`` all use this test.

``===`` compares the members and ignores the tag, as for strings, so
``unicode('abc') === 'abc'`` and a set or table finds a cset by its
members. ``sort`` orders csets by their member sequences. Hashing is
unchanged.

.. _sec-malformed:

7.4 Malformed UTF-8
-------------------

Tagging does not validate. No operation on a tagged string fails or
raises an error because the bytes are not well-formed UTF-8, with one
exception, ``uord()``. The bytes are never altered: a string that
arrives malformed is written out with the same bytes. What the
runtime defines is how such bytes divide into characters.

**What gets tagged.** ``unicode(s)`` and a read in mode ``i`` tag a
string that holds at least one *sequence*: a lead byte followed,
inside the string, by the number of continuation bytes (``10xxxxxx``)
that the lead byte announces. A string with high bytes but no
sequence, such as ``char(255)``, stays untagged. A literal is tagged
on any non-ASCII byte (:ref:`section 3 <sec-promo>`).

**How characters are counted.** At each position of a tagged string
the next character is

- an ASCII byte;
- a sequence as above, two to four bytes long; or
- any other byte, alone: a continuation byte with no lead byte before
  it, a byte from F8 to FF, or a lead byte whose sequence is cut short
  by the end of the string or by a byte that is not a continuation
  byte.

Each bad byte therefore counts as one character, every byte of the
string belongs to exactly one character, and no walk reads past the
end of the string. ``*s``, ``s[i]``, ``!s``, ``move()`` and the rest
apply this division and nothing else: ``unicode("é\xff")`` has two
characters, and its second is the one-byte string ``"\xff"``.

**Sequences that are not valid.** A sequence can have the right shape
and still not be UTF-8: an overlong encoding (``"\xc0\x80"``), an
encoded surrogate (``"\xed\xa0\x80"``), or a value above U+10FFFF
(``"\xf4\x90\x80\x80"``). For counting, subscripting and scanning it
is one character of its full width. It is never taken for the
codepoint it appears to encode:

- In a cset test it stands for its lead byte, which is tested in the
  bitmap like any one-byte character.
- Converted to a cset, each of its bytes becomes a member by its byte
  value. Cset literals are read the same way.
- ``map()`` treats it, and any stray byte, as a character distinct
  from every codepoint, so it is mapped only by an identical byte
  sequence in the second argument.
- ``uord()`` rejects it.

**Joining and reversing.** Because a cut sequence is separate
one-byte characters, an operation that brings its bytes together
makes a character of them. ``||`` of a string that ends in a lead
byte and one that starts with its continuation bytes gives a string
in which they are one character, when either operand is tagged
(:ref:`section 5 <sec-concat>`). ``reverse()`` keeps each character's
bytes in order and so can bring stray bytes together: a tagged
``"é\xa9\xc3"`` (three characters) reverses to ``"éé"``. Substring
assignment recounts the assembled string for the same reason.

**Strict conversion.** ``uord(s)`` accepts exactly one well-formed
character and raises error 205 for anything else
(:ref:`section 4 <sec-uchar>`), and ``uchar(i)`` produces only
well-formed UTF-8. A program that has to reject malformed input
checks it itself; ``uord()`` applied to each character, with error
conversion (``&error``), is one such check.

.. _sec-package:

7.5 The ``unicode`` package
---------------------------

The ``unicode`` package in the class library names the characters of
the common scripts and adds the operations that text in them needs,
so that a program does not spell out codepoint ranges. It needs a
Unicode build: in a build without the feature the package is still
compiled, and a program that uses any of it stops with a message that
names the missing feature. ``import unicode`` makes its procedures
available by their short names, and ``unicode::number(s)`` names one
explicitly where a program has a procedure of the same name.

Every procedure and method of the package reads its string arguments
as text: an untagged string that holds UTF-8, such as a line read
without ``i``, is treated as ``unicode()`` of it, and the results are
tagged. A byte that belongs to no character counts as one character,
as it does in scanning (:ref:`section 7.4 <sec-malformed>`).

**Languages.** ``language(code)`` returns the object for an ISO 639-1
code, and fails for any other code; ``languages()`` generates the
codes:

.. list-table::
   :header-rows: 1

   * - Script
     - Languages
   * - Latin
     - ``en`` English, ``es`` Spanish, ``fr`` French, ``de`` German,
       ``tr`` Turkish
   * - Arabic
     - ``ar`` Arabic, ``fa`` Farsi, ``ur`` Urdu
   * - Hebrew
     - ``he`` Hebrew
   * - Indic
     - ``hi`` Hindi (Devanagari), ``bn`` Bengali, ``ta`` Tamil
   * - Greek, Cyrillic
     - ``el`` Greek, ``ru`` Russian, ``uk`` Ukrainian
   * - CJK
     - ``zh`` Chinese, ``ja`` Japanese, ``ko`` Korean
   * - Thai
     - ``th`` Thai

Each language is created once, on first use. Every language has the
same fields, so code written for one works for any other.

.. list-table::
   :header-rows: 1

   * - Field or method
     - Meaning
   * - ``code``, ``name``
     - The ISO 639-1 code and the English name.
   * - ``letters``
     - The letters of the language's alphabet or script.
   * - ``digits``
     - The decimal digits the language writes: ``٠`` to ``٩`` in
       Arabic, ``۰`` to ``۹`` in Farsi and Urdu, the script's own
       digits in Hindi, Bengali, Tamil and Thai, ASCII and full-width
       digits in Chinese, Japanese and Korean, ASCII elsewhere.
   * - ``marks``
     - The combining marks the script uses.
   * - ``punct``
     - ASCII punctuation and the script's own.
   * - ``joiners``
     - The characters that stand inside a word and are neither letters
       nor marks: the zero width non-joiner and joiner in the Arabic
       and Indic scripts, and tatweel in the Arabic script; empty
       elsewhere.
   * - ``ucase``, ``lcase``
     - The upper and lower case letters, as csets like ``&ucase`` and
       ``&lcase``; empty in a script without case. A lower case
       letter whose capital is not one character, German ``ß`` and
       Greek ``ΐ`` and ``ΰ``, is in ``lcase``.
   * - ``number(s)``
     - ``s``, written only in the language's digits, as an integer;
       it fails on any other string. An integer ``s`` is read as its
       digits.
   * - ``strip(s, c)``
     - ``s`` without the characters of ``c``; ``c`` defaults to
       ``marks``.
   * - ``upper(s)``, ``lower(s)``
     - ``s`` with the language's letters in the other case, one
       character for one: Turkish maps ``i`` to ``İ`` and ``ı`` to
       ``I``. A script without case leaves ``s`` as it is, and so does
       a letter whose other case is not one character, such as German
       ``ß``. Greek ``lower()`` gives ``σ`` for every ``Σ``; final
       sigma depends on the next character.
   * - ``words(s)``
     - Generates the words of ``s``. A word starts at a letter and
       runs over the letters, marks and ``joiners`` that follow, so
       Farsi ``می‌خواهم`` is one word. An apostrophe ends a word.

Languages also have the fields their readers expect: ``harakat`` in
Arabic, Farsi and Urdu; ``niqqud`` and ``finals`` in Hebrew;
``matras`` in Hindi, Bengali and Tamil; ``tonos`` in Greek;
``vowels`` in Russian and Ukrainian; ``han`` in Chinese, Japanese
and Korean, the ideographs with the iteration mark ``々``, ``〆`` and
the ideographic zero ``〇``; ``hiragana``, ``katakana`` and ``kanji`` in Japanese;
``syllables`` and ``jamo`` in Korean. The classes follow the
scripts: ``Farsi`` is a subclass of ``Arabic`` with its added
letters and its own digits, ``Urdu`` a subclass of ``Farsi``,
Spanish, French, German and Turkish subclasses of ``English``, and
Chinese, Japanese and Korean share the ``CJK`` class. Thai writes no
spaces between words, so ``words()`` gives the runs of Thai text
between spaces and punctuation.

.. code-block:: unicon

   import unicode

   procedure main()
      local ar
      ar := language("ar")
      write(ar.strip("مَرْحَبًا", ar.harakat))
      write(ar.number("١٤٠٣") + language("fa").number("۱۴۰۳"))
      every write(language("he").words("בית־הספר שלום"))
   end

Output::

   مرحبا
   2806
   בית
   הספר
   שלום

**Across scripts.** ``letters()``, ``digits()``, ``marks()``,
``punct()``, ``spaces()``, ``symbols()``, ``math()`` and
``currency()`` are the characters of the Unicode general categories
L, Nd, M, P, Zs, S, Sm and Sc, in every script.

**Emoji.** ``emoji(group)`` is the emoji of one group of Unicode
Technical Standard #51 :cite:`Unicode:UTS51` that are one character,
alone or followed by the emoji presentation selector U+FE0F:
``smileys``, ``people``, ``animals``, ``food``, ``travel``,
``activities``, ``objects``, ``symbols``, ``flags``, or
``component``, the skin tones and hair styles that modify other
emoji. ``emoji()`` is every group but ``component``, and
``emoji_groups()`` generates the group names. An emoji written as a
sequence, such as a keycap, a flag of two regional indicators or a
family joined by zero width joiners, is several characters and is not
in these sets; ``grapheme()`` takes it whole.

.. code-block:: unicon

   import unicode

   procedure main()
      "🍕 and 🐱 and 😂" ? while tab(upto(emoji())) do
         writes(move(1), " ")
      write()
      write(*emoji("smileys"), " ", any(emoji("food"), "🍕"))
   end

Output::

   🍕 🐱 😂 
   164 2

**Other procedures.** ``number(s)`` reads the decimal digits of any
one script as an integer; an integer argument is read as its digits.
It fails on an empty string, on a string with any character that is
not a digit, and on digits of two scripts. ``strip(s, c)`` is the
procedure behind the method, and ``ucset(lo, hi, ...)`` is the cset
of the codepoints ``lo`` to ``hi`` for each pair of arguments.

**Data.** The categories come from the Unicode Character Database
:cite:`Unicode:Standard`; the package records them as codepoint
ranges, generated from ``UnicodeData.txt`` of Unicode 13.0 and
``emoji-test.txt`` of Emoji 18.0, so a program reads no data file.
The category sets hold the characters of Unicode 13.0, so an emoji
added after that version is in the emoji sets and not in
``symbols()``.

**Graphemes.** ``grapheme()`` is a scanning function like
``move(1)`` that takes one user-perceived character: a base character
and the combining marks after it, an emoji sequence joined by zero
width joiners or spelled with tag characters, a Hangul syllable
written as jamo, a pair of regional indicators (a flag), a Devanagari
or Bengali conjunct, or CR LF. A control character is a cluster
alone, and a zero width joiner joins only two emoji. These are the
rules of Unicode Standard Annex #29 for extended grapheme clusters
:cite:`Unicode:UAX29`, without its prepend rule; the emoji that a
joiner joins are the one-character emoji of ``emoji()``.
``grapheme()`` scans the subject as it is, so in an untagged subject
each byte of a character outside ASCII is taken alone, and it
restores ``&pos`` when it is resumed.
``graphemes(s)`` generates the clusters of ``s``, and ``glen(s)``
counts them. ``*s`` still counts codepoints:

.. code-block:: unicon

   import unicode

   procedure main()
      local s
      s := "مَرْحَبًا"
      s ? while writes(grapheme(), " ")
      write()
      write(*s, " ", glen(s), " ", glen("नमस्ते"))
   end

Output::

   مَ رْ حَ بً ا 
   9 5 3

.. _sec-examples:

8. Examples
===========

These examples assume a Unicon build with ``Unicode`` in
``&features``. Non-ASCII literals are tagged at compile time, so
``"café"`` already has a text view: ``*s`` and ``s[i]`` are
codepoints. The programs under ``tests/unicode/`` are the
executable form of this section; ``languages.icn`` is a longer
script sample. Where an example builds a character set by hand, it
is shown a second time with the ``unicode`` package
(:ref:`section 7.5 <sec-package>`).

.. _sec-ex-size:

8.1 Length and subscript
------------------------

``*s`` is 4, not 5. ``s[4]`` is the letter é, not a continuation
byte:

.. code-block:: unicon

   procedure main()
      local s, i
      s := "café"
      write("*s = ", *s)
      every i := 1 to *s do
         write("s[", i, "] = ", s[i])
   end

Output::

   *s = 4
   s[1] = c
   s[2] = a
   s[3] = f
   s[4] = é

``"hello"`` is untagged ASCII, so ``*`` and ``[]`` still mean
bytes, which for ASCII are the same as codepoints.

.. _sec-ex-convert:

8.2 ``unicode()``, ``uchar()``, and ``uord()``
----------------------------------------------

``unicode(s)`` tags non-ASCII UTF-8 and ``bytes(s)`` clears the tag.
``uchar`` / ``uord`` are the codepoint pair; ``char`` / ``ord`` stay
byte-oriented (:ref:`section 4 <sec-uchar>`):

.. code-block:: unicon

   procedure main()
      write(*unicode("hello"))
      write(*unicode("café"))
      write(unicode("café")[4])
      write(*bytes("café"), " ", image(bytes("café")[4]))
      write(uord(uchar(233)))
      write(*uchar(233))
      write(char(65), " ", ord("A"))
   end

Output::

   5
   4
   é
   5 "\xc3"
   233
   1
   A 65

``uord`` on more than one codepoint is error 205.

.. _sec-ex-concat:

8.3 Concatenation
-----------------

``||`` tags the result if either operand is tagged, and adds
cached codepoint counts when both are known
(:ref:`section 5 <sec-concat>`):

.. code-block:: unicon

   procedure main()
      write(*("café" || "naïve"))
      write(*("café" || "hello"))
      write(*("hello" || "café"))
   end

Output::

   9
   9
   9

``string(a, b, ...)`` concatenates too and keeps the tag
(:ref:`section 7.1 <sec-string>`).

.. _sec-ex-scan:

8.4 Scanning
------------

On a tagged subject, ``move``, ``tab``, ``pos``, and the pattern
functions use codepoint positions:

.. code-block:: unicon

   procedure main()
      &subject := "café naïve"
      &pos := 1
      write(move(4))
      &pos := 1
      write(tab(5))
      &pos := 1
      write(pos(1))
      &pos := 1
      write(=(Len(3) || Any('éè')), " ", &pos)
   end

Output::

   café
   café
   1
   café 5

.. _sec-ex-io:

8.5 ``open()`` mode ``i``
-------------------------

Without ``i``, ``reads()`` is untagged (byte ``*``). With ``i``,
the same UTF-8 is tagged (:ref:`section 6 <sec-io>`):

.. code-block:: unicon

   procedure main()
      local f, s
      f := open("uio.dat", "wu") | stop("open")
      writes(f, "café")
      close(f)

      f := open("uio.dat", "r") | stop("open")
      s := reads(f, 100)
      close(f)
      write(*s)

      f := open("uio.dat", "ri") | stop("open")
      s := reads(f, 100)
      close(f)
      write(*s)
      write(s[4])
      remove("uio.dat")
   end

Output::

   5
   4
   é

.. _sec-ex-tag:

8.6 Content vs. tag
-------------------

Untagged UTF-8 from a file, or built from ``char()`` bytes, has
byte ``*``. ``unicode()`` is the text view and ``bytes()`` the byte
view, and ``string()`` leaves the view as it is. The two sizes
disagree exactly when the payload is multi-byte
(:ref:`section 7.2 <sec-tests>`), whichever view ``s`` is in:

.. code-block:: unicon

   procedure main()
      local raw, s
      raw := char(195) || char(169)    # UTF-8 of é, untagged
      write(*raw)
      write(*unicode(raw))
      write(*string(unicode(raw)))
      every s := raw | "café" | "cafe" do
         write(if *unicode(s) ~= *bytes(s) then "text" else "ascii")
   end

Output::

   2
   1
   1
   text
   text
   ascii

.. _sec-ex-cset:

8.7 Character sets
------------------

A cset literal with Arabic letters holds codepoints
(:ref:`section 7.3 <sec-csets>`). The program splits words on
anything but a space, takes the sun letters out of the alphabet to
leave the moon letters, and strips the vowel marks U+064B to U+0652
with the complement of their cset:

.. code-block:: unicon

   procedure main()
      local letters, sun, harakat, plain
      "السلام عليكم" ? while tab(upto(~unicode(' '))) do
         write(tab(many(~unicode(' '))))
      letters := 'ابتثجحخدذرزسشصضطظعغفقكلمنهوي'
      sun := 'تثدذرزسشصضطظلن'
      write(string(letters -- sun))
      write(*~' ', " ", *~unicode(' '))
      harakat := ''
      every harakat ++:= uchar(16r64b to 16r652)
      plain := ""
      "مَرْحَبًا" ? while plain ||:= tab(many(~harakat)) do
         tab(many(harakat))
      write(plain)
   end

Output::

   السلام
   عليكم
   ابجحخعغفقكمهوي
   255 1114111
   مرحبا

``~' '`` is an untagged cset, so it would stop at the first Arabic
letter; ``~unicode(' ')`` is the one to use on text.

With the ``unicode`` package, ``words()`` and the ``harakat`` field
replace the hand-built sets:

.. code-block:: unicon

   import unicode

   procedure main()
      local ar
      ar := language("ar")
      every write(ar.words("السلام عليكم"))
      write(ar.strip("مَرْحَبًا", ar.harakat))
   end

Output::

   السلام
   عليكم
   مرحبا

.. _sec-ex-grapheme:

8.8 Grapheme clusters
---------------------

The runtime counts codepoints, so a letter with its combining marks
is several characters (:ref:`section 1.4 <sec-scope>`). A program
that wants them together scans for a base character followed by any
marks, with the marks as a cset. Here the marks are the combining
diacritical marks U+0300 to U+036F and the Arabic vowel marks U+064B
to U+0652; a program adds the ranges of the scripts it handles:

.. code-block:: unicon

   procedure main()
      local marks, s, g, n
      marks := ''
      every marks ++:= uchar((16r300 to 16r36F) | (16r64B to 16r652))
      s := "مَرْحَبًا"
      write(*s)
      n := 0
      s ? while g := move(1) || (tab(many(marks)) | "") do
         write(n +:= 1, ": ", g, " (", *g, ")")
      s := "e" || uchar(16r301)
      write(*s, " ", if s == "é" then "equal" else "different")
   end

Output::

   9
   1: مَ (2)
   2: رْ (2)
   3: حَ (2)
   4: بً (2)
   5: ا (1)
   2 different

The nine codepoints form five clusters. The last line shows that a
decomposed letter is two characters and is not equal to its
precomposed form.

With the ``unicode`` package, ``graphemes()`` does the scanning, and
``glen()`` counts the decomposed letter as one character:

.. code-block:: unicon

   import unicode

   procedure main()
      local s, g, n
      s := "مَرْحَبًا"
      write(*s)
      n := 0
      every g := graphemes(s) do
         write(n +:= 1, ": ", g, " (", *g, ")")
      s := "e" || uchar(16r301)
      write(*s, " ", glen(s))
   end

Output::

   9
   1: مَ (2)
   2: رْ (2)
   3: حَ (2)
   4: بً (2)
   5: ا (1)
   2 1

.. _sec-ex-scripts:

8.9 Scanning in several scripts
-------------------------------

The cset functions work the same way in every script: a cset literal
or a range built with ``uchar()`` names the characters, and ``upto``,
``many``, ``tab`` and ``move`` count codepoints. The examples below
cover Semitic (Arabic, Hebrew), Iranian (Farsi), Indo-Aryan (Hindi),
Hellenic (Greek), Slavic (Russian), Sinitic (Chinese), Japanese and
Korean text. Text in a right-to-left script is stored first character
first, so scanning moves in reading order; how the output lines are
laid out is up to the terminal or editor that shows them.

**Arabic and Farsi.** Farsi writes with the Arabic alphabet plus
پ چ ژ گ, and uses its own forms of kaf and yeh. The first part finds
the letters of a Farsi sentence that are not in the Arabic alphabet;
the second rewrites Arabic kaf and yeh in their Farsi forms with
``map()``, which maps codepoints:

.. code-block:: unicon

   procedure main()
      local persian, found
      persian := 'پچژگکی'
      found := ""
      "پدر و پسر چای خوردند" ? while tab(upto(persian)) do
         found ||:= move(1)
      write(found)
      write(map("كتب علي رسالة", "يك", "یک"))
   end

Output::

   پپچی
   کتب علی رسالة

With the ``unicode`` package:

.. code-block:: unicon

   import unicode

   procedure main()
      local persian, found
      persian := language("fa").letters -- language("ar").letters
      found := ""
      "پدر و پسر چای خوردند" ? while tab(upto(persian)) do
         found ||:= move(1)
      write(found)
      write(map("كتب علي رسالة", "يك", "یک"))
   end

The output is the same.

**Hebrew.** Words are runs of Hebrew letters, so the maqaf in
בית־הספר separates two words as a space does. The second count is the
number of final letter forms:

.. code-block:: unicon

   procedure main()
      local letters, finals, s, n
      letters := 'אבגדהוזחטיכךלמםנןסעפףצץקרשת'
      finals := 'ךםןףץ'
      s := "בית־הספר שלום"
      s ? while tab(upto(letters)) do
         write(tab(many(letters)))
      n := 0
      s ? every upto(finals) do n +:= 1
      write(n)
   end

Output::

   בית
   הספר
   שלום
   1

With the ``unicode`` package:

.. code-block:: unicon

   import unicode

   procedure main()
      local he, s, n
      he := language("he")
      s := "בית־הספר שלום"
      every write(he.words(s))
      n := 0
      s ? every upto(he.finals) do n +:= 1
      write(n)
   end

The output is the same.

**Greek.** The letters are the range U+0386 to U+03CE, which includes
the vowels with tonos; the count is the number of accented vowels:

.. code-block:: unicon

   procedure main()
      local letters, tonos, s, n
      letters := ''
      every letters ++:= uchar(16r386 to 16r3CE)
      tonos := 'άέήίόύώ'
      s := "Καλημέρα κόσμε"
      s ? while tab(upto(letters)) do
         write(tab(many(letters)))
      n := 0
      s ? every upto(tonos) do n +:= 1
      write(n)
   end

Output::

   Καλημέρα
   κόσμε
   2

With the ``unicode`` package:

.. code-block:: unicon

   import unicode

   procedure main()
      local el, s, n
      el := language("el")
      s := "Καλημέρα κόσμε"
      every write(el.words(s))
      n := 0
      s ? every upto(el.tonos) do n +:= 1
      write(n)
   end

The output is the same.

**Russian.** ``upto()`` generates the position of each vowel:

.. code-block:: unicon

   procedure main()
      local vowels, n
      vowels := 'аеёиоуыэюяАЕЁИОУЫЭЮЯ'
      n := 0
      "Привет, мир" ? every upto(vowels) do n +:= 1
      write(n)
   end

Output::

   3

With the ``unicode`` package:

.. code-block:: unicon

   import unicode

   procedure main()
      local n
      n := 0
      "Привет, мир" ? every upto(language("ru").vowels) do n +:= 1
      write(n)
   end

The output is the same.

**Hindi.** A sentence ends at the danda ``।`` or a question mark. The
vowel signs are combining codepoints, and they stay with the words
around them:

.. code-block:: unicon

   procedure main()
      "नमस्ते। आप कैसे हैं?" ? while write(tab(upto('।?'))) do {
         move(1)
         tab(many(' '))
         }
   end

Output::

   नमस्ते
   आप कैसे हैं

With the ``unicode`` package:

.. code-block:: unicon

   import unicode

   procedure main()
      local hi
      hi := language("hi")
      "नमस्ते। आप कैसे हैं?" ? while write(tab(upto(hi.punct))) do {
         move(1)
         tab(many(' '))
         }
   end

The output is the same.

**Chinese.** Clauses end at full-width punctuation:

.. code-block:: unicon

   procedure main()
      "你好，世界！今天很好。" ? while write(tab(upto('，！。'))) do
         move(1)
   end

Output::

   你好
   世界
   今天很好

With the ``unicode`` package:

.. code-block:: unicon

   import unicode

   procedure main()
      "你好，世界！今天很好。" ? while write(tab(upto(language("zh").punct))) do
         move(1)
   end

The output is the same.

**Japanese.** Ranges for hiragana (U+3041 to U+309F) and the common
kanji (U+4E00 to U+9FFF) split a sentence into its runs:

.. code-block:: unicon

   procedure main()
      local hiragana, kanji
      hiragana := ''
      every hiragana ++:= uchar(16r3041 to 16r309F)
      kanji := ''
      every kanji ++:= uchar(16r4E00 to 16r9FFF)
      "日本語を勉強します" ? while not pos(0) do
         write(tab(many(kanji)), " kanji") |
            write(tab(many(hiragana)), " hiragana")
   end

Output::

   日本語 kanji
   を hiragana
   勉強 kanji
   します hiragana

With the ``unicode`` package:

.. code-block:: unicon

   import unicode

   procedure main()
      local ja
      ja := language("ja")
      "日本語を勉強します" ? while not pos(0) do
         write(tab(many(ja.kanji)), " kanji") |
            write(tab(many(ja.hiragana)), " hiragana")
   end

The output is the same.

**Korean.** Each Hangul syllable block is one codepoint in the range
U+AC00 to U+D7A3, so the size of a word is its number of syllables:

.. code-block:: unicon

   procedure main()
      local hangul, w
      hangul := ''
      every hangul ++:= uchar(16rAC00 to 16rD7A3)
      "안녕하세요 세계" ? while tab(upto(hangul)) do {
         w := tab(many(hangul))
         write(w, " ", *w)
         }
   end

Output::

   안녕하세요 5
   세계 2

With the ``unicode`` package:

.. code-block:: unicon

   import unicode

   procedure main()
      local w
      every w := language("ko").words("안녕하세요 세계") do
         write(w, " ", *w)
   end

The output is the same.

.. _sec-status:

9. Operations on tagged strings
===============================

This section lists what each operation does when a string is tagged.
On an untagged string every operation is byte-oriented, as it is in a
build without the feature.

.. _sec-op-subscript:

9.1 Size, subscripts, sections, and assignment
----------------------------------------------

``*s`` is the codepoint count, from the cached count when there is
one. ``s[i]`` and ``s[i:j]`` take codepoint positions, whether ``s``
is a variable or a value. Element generation (``!s``) and random
selection (``?s``) yield one complete character, matching ``s[i]``.

A result is tagged by its own content, not because its source was
tagged: a subscript or section is tagged, with its count, only when
the extracted bytes hold a multi-byte character. A section of a
tagged string can be ASCII, and is then untagged.

Substring assignment (``s[i] := x`` and ``s[i:j] := x``) replaces the
characters selected by codepoint position. The new value of ``s`` is
tagged if either ``s`` or ``x`` was tagged, and its count is taken
from a scan of the assembled string rather than from its three parts,
since the assigned text can complete or break a sequence where the
parts meet. As for byte strings, the assignment produces the variable
``s[i]``, which covers the assigned text and can be assigned
again. ``!s[i:j]`` generates the characters of the section as
variables, and when they are assigned in turn, as in
``every !s[i:j] := x``, the section keeps its length in characters.
Assigning the empty string to all of a tagged string leaves an
empty tagged string, which behaves as the empty string.

.. _sec-op-scan:

9.2 Scanning and string analysis
--------------------------------

``&pos`` counts codepoints on a tagged ``&subject``. ``move``,
``tab``, ``pos``, ``=s``, and assignment to ``&pos`` all work in
those positions; only the conversion from a position to a byte offset
is specific to tagged strings. The substring ``move`` or ``tab``
returns is tagged, with its count, when it holds a multi-byte
character.

``many``, ``any``, ``upto``, ``bal``, and ``trim`` walk a tagged
string by codepoint, so the positions they take and return are
codepoint positions. Each character is tested against the cset by
its codepoint (:ref:`section 7.3 <sec-csets>`), so
``tab(many('абв'))`` works on Cyrillic text. A multi-byte character
is never matched by the raw byte values of its encoding, so
continuation bytes are never treated as independent characters and
``trim`` never cuts inside a character.

``find`` and ``match`` compare strings, not csets, and compare bytes:
UTF-8 is self-synchronizing, so a byte match that begins and ends at
character boundaries is a match of characters. A match that would end
inside a multi-byte character of the subject is rejected, so
``find("\xc3", "é")`` fails. Bounds and returned positions are
codepoint positions, and the default starting position is ``&pos``
when the subject defaults to ``&subject``. ``find`` tests each
character boundary, including the last one, so ``find("", s)``
generates ``*s + 1`` positions.

Pattern matching (``=p``, ``??`` and the pattern functions) works in
characters on a tagged subject. ``Len(n)``, ``Pos(n)``, ``Rpos(n)``,
``Tab(n)`` and ``Rtab(n)`` count characters; ``Any``, ``NotAny``,
``Span``, ``Nspan``, ``Break`` and ``Breakx`` test each character
against the cset by its codepoint; ``Arb`` and ``Bal``
extend the match a character at a time; and the cursor assignment
``.>`` stores a character position. A string in a pattern is compared
byte for byte, as with ``=s``, and fails when it would end inside a
character of the subject, so the cursor is always on a character
boundary. The substrings that ``=p`` and ``??`` produce,
and the values that ``->`` and ``=>`` assign, are tagged, with their
counts, when they hold a multi-byte character. A procedure called
during the match sees ``&pos`` in characters, and so does a monitor
that receives the ``E_Spos`` events. When the text that ``??`` matched
is assigned to, the search goes on after the new text.

A regular expression literal, ``<...>``, may hold characters outside
ASCII. Each is one item, so in ``<aï+>`` the ``+`` repeats ``ï``, and a
range in brackets, such as ``<[ا-ي]+>``, covers the codepoints between
its ends. With ``-b``, and in a build without Unicode, such a
character is a syntax error.

.. _sec-op-strfunc:

9.3 String functions
--------------------

``reverse`` reverses the order of the characters and leaves each
character's bytes intact; a byte-for-byte reversal would break
multi-byte sequences. ``reverse(reverse(s)) = s`` holds byte for byte
on well-formed UTF-8 (for malformed input see
:ref:`section 7.4 <sec-malformed>`).

``left``, ``right``, ``center``, ``repl``, ``detab``, ``entab``, and
``map`` count codepoints. Widths, truncation, and padding are in
codepoints, and a pad string is repeated character by character, so
``left("a", 4, "·")`` is four characters of valid UTF-8. ``detab``
and ``entab`` count each codepoint as one column
(:ref:`section 1.4 <sec-scope>`). ``map`` pairs the second and third
arguments by codepoint, so their codepoint counts must be equal
(error 208 otherwise), and a later duplicate in the second argument
overrides an earlier one, as with bytes. A result is tagged only if
it contains a multi-byte character.

.. _sec-op-compare:

9.4 Comparison, sorting, and keys
---------------------------------

String comparison (``==``, ``<<`` and the rest), ``===`` and ``sort``
compare bytes and ignore the tag. UTF-8 byte order is codepoint
order, so no tagged form is needed.

Table and set key equality, lookup, and membership ignore the tag as
well. Hashing and equality use the masked byte length and the bytes
(:ref:`section 2.3 <sec-strlen>`), so a tagged literal, a
byte-identical untagged string from a file, and a string tagged with
``unicode()`` compare equal and are interchangeable as keys.

.. _sec-poscache:

9.5 The position cache
----------------------

A codepoint position has to be turned into a byte offset, and UTF-8
gives no way to do that but to walk. Each thread remembers the last
tagged string it counted or sought in: its codepoint count, and the
last codepoint position and byte offset found. A seek walks from the
nearest of the start of the string, that remembered position and,
when the count is known, the end, forward or backward.

Scanning moves ``&pos`` a little at a time, and a loop over ``s[i]``
or ``s[i:j]`` steps by one, so each walks every character once and a
pass costs time proportional to the length of the string
(:ref:`section 10.3 <sec-utf8-bench>`). A string with no cached
count, such as one built by joining long untagged pieces onto tagged
text, is counted once.

The cache holds one string per thread: alternating between two long
strings, or jumping at random within one, still walks the distance
between positions. ``!s`` carries its own byte offset from one
character to the next and does not use the cache. Only strings whose
bytes cannot change are remembered; a cset converted to a string for
``c[i]`` is walked from the start instead. The collector keeps the
remembered string in step with the string region.

.. _sec-limits:

9.6 Limits
----------

**Input.** Mode ``i`` is not available for pseudo-terminals, DBM
databases, SSH and SFTP handles, or cryptographic handles, and there
is no default that makes ``open()`` tag without it
(:ref:`section 6.2 <sec-io-mode>`).

**Text beyond codepoints.** Normalization, case mapping that is not
one character for one, and display width are not handled
(:ref:`section 1.4 <sec-scope>`); the ``unicode`` package maps case
one character for one, per language. Grapheme clusters are scanned by
the ``unicode`` package, which leaves out the prepend rule of UAX #29
(:ref:`section 7.5 <sec-package>`).

**Byte-oriented library code.** Library procedures that are defined
on bytes take the byte view of what they are given with ``bytes()``
(:ref:`section 7 <sec-api>`): the JSON and YAML writers, the XML
parser, URL, MD5, base64, quoted-printable and hex encoding, the
crypto classes, ``format_escape()``, ``hash_code()``, the binary
packing and conversion procedures (``binary``, ``bincvt``,
``signed``, ``unsigned`` and ``packunpk``), sending by the network
client classes, the ``Content-Length`` of the HTTP and SOAP code,
``PacketSpec``, and the EBCDIC tables. Their results are bytes: the
XML parser returns content as untagged UTF-8, and ``unicode()`` gives
its text view. Other code that
walks UTF-8 a byte at a time, such as the ``UTF8`` class library
:cite:`Unicon:utf8lib`, assumes that indexing is byte-oriented, which
does not hold for a tagged string. Such code takes the byte view the
same way and keeps its own UTF-8 constants untagged: built from
``char()`` bytes, as in uscribe's LaTeX writer, or translated with
``-b``. The ``UTF8`` library is not adapted; its tests are skipped
when the feature is enabled, and it remains usable in a build without
it. It provides scanning primitives with no native equivalent.

**Random access.** There is no index from codepoint positions to
byte offsets. Random access to a long tagged string, or alternating
between two long strings, walks the distance between positions
(:ref:`section 9.5 <sec-poscache>`).

.. _sec-perf:

10. Performance
===============

:ref:`Section 2 <sec-design>` requires that ASCII content cost what
it costs without the feature. :ref:`Section 10.1 <sec-bench-suite>`
compares Unicon before this feature with Unicon built with
``--enable-unicode``.
:ref:`Section 10.2 <sec-ascii-bench>` isolates ASCII string and cset
operations with the feature compiled out versus compiled in.
:ref:`Section 10.3 <sec-utf8-bench>` measures what tagged text costs
against the same bytes left untagged.

All three ran on one 64-bit Linux host (Intel Xeon, 4 cores,
2.7 GHz, gcc 13.3.0). Instruction counts are from ``valgrind
--tool=callgrind``.

.. _sec-bench-suite:

10.1 ``tests/bench`` suite
--------------------------

``./run-benchmark`` averages three executions of each program; each
side below is the mean of two such runs. The suite is a mix of
allocation, arithmetic, and some string work; it is not an isolated
string microbenchmark (:ref:`section 10.2 <sec-ascii-bench>`).
Sequential elapsed times, seconds:

.. list-table::
   :header-rows: 1

   * - program
     - before
     - Unicode compiled in
     - difference
   * - concord
     - 0.807
     - 0.813
     - +0.7%
   * - deal
     - 0.829
     - 0.898
     - +8.3%
   * - ipxref
     - 0.524
     - 0.491
     - -6.3%
   * - queens
     - 0.716
     - 0.736
     - +2.8%
   * - rsg
     - 0.749
     - 0.770
     - +2.8%
   * - binary-trees
     - 1.203
     - 1.274
     - +5.9%
   * - fannkuch
     - 0.493
     - 0.494
     - +0.2%
   * - fasta
     - 0.447
     - 0.448
     - +0.2%
   * - k-nucleotide
     - 1.634
     - 1.642
     - +0.5%
   * - mandelbrot
     - 1.367
     - 1.376
     - +0.7%
   * - meteor-contest
     - 0.877
     - 0.849
     - -3.2%
   * - n-body
     - 0.681
     - 0.651
     - -4.4%
   * - pidigits
     - 1.128
     - 1.119
     - -0.8%
   * - regex-dna
     - 1.369
     - 1.418
     - +3.6%
   * - reverse-complement
     - 1.328
     - 1.365
     - +2.8%
   * - spectral-norm
     - 0.483
     - 0.482
     - -0.2%

Most programs differ by a few percent in either direction. Two are
slower in both runs:

- ``deal`` shuffles with ``!x :=: ?x`` and calls ``map()`` and
  ``--`` on short strings. It executes 2.8% more instructions with
  Unicode compiled in, spread over the interpreter loop, ``invoke``,
  ``map()``, substring assignment and cset conversion rather than one
  hot spot; on this host that shows as about 8% in time. On an
  AMD Ryzen 9 9950X, the same comparison put ``deal`` at -1.1%.
- ``binary-trees`` runs worker threads that wait with ``delay()``.
  Its instruction count differs by a factor of two between two runs
  of the same build, so its time measures scheduling, not string
  work.

The concurrent programs (``chameneos-redux``, ``thread-ring``) were
within 1% and vary more between runs than that.

.. _sec-ascii-bench:

10.2 ASCII string and cset operations
-------------------------------------

``tests/bench/strascii/`` times one untagged ASCII operation per
program. The two interpreters are built from the same source without
``--enable-unicode`` and with it; the strings and csets stay untagged
either way. ``cpu`` is milliseconds from ``&time``, the mean of three
runs on each side; wall time matched it to within 1%.

.. list-table::
   :header-rows: 1

   * - program
     - n
     - CPU off
     - CPU on
     - difference
   * - ``*s``
     - 100,000,000
     - 3548
     - 3487
     - -2%
   * - ``s[i]``
     - 4,000
     - 7174
     - 8067
     - +12%
   * - ``a || b``
     - 40,000,000
     - 1694
     - 1727
     - +2%
   * - ``s ||:= piece``
     - 80,000,000
     - 2976
     - 3008
     - +1%
   * - ``s[i:j]``
     - 20,000,000
     - 1831
     - 1960
     - +7%
   * - ``!s``
     - 7,000
     - 5828
     - 6706
     - +15%
   * - ``move(1)``
     - 16,000
     - 3177
     - 3149
     - -1%
   * - ``tab(&pos+1)``
     - 13,000
     - 3561
     - 3419
     - -4%
   * - ``find()``
     - 400,000
     - 5326
     - 5008
     - -6%
   * - ``match()``
     - 70,000,000
     - 3653
     - 3482
     - -5%
   * - ``reverse()``
     - 14,000,000
     - 5214
     - 5279
     - +1%
   * - ``upto()``
     - 1,500
     - 86
     - 90
     - +5%
   * - ``tab(many(c))``
     - 4,000
     - 712
     - 727
     - +2%
   * - cset ``++ ** --``
     - 6,000,000
     - 1163
     - 1102
     - -5%

The shell ``time`` of ``make run`` was 46.2 s with Unicode compiled
out and 47.5 s with it compiled in (mean of three on each side). Most
programs are within a few percent either way. ``s[i]``, ``!s`` and
``s[i:j]`` are slower; callgrind counts 3.5% more instructions for
``s[i]`` and 2.5% more for ``!s``, so on this host the time
difference is several times the instruction difference. On macOS
arm64 (clang 21), every program in this suite was within 3%, with
``s[i]`` at +1% and ``!s`` at 0%.

None of the extra instructions walk UTF-8: untagged ASCII never
takes a tagged branch. They come from work that a build without the
feature does not contain:

- ``StrLen`` is ``(q).dword & ByteLenMask`` rather than the whole
  word, so every length read pays an extra AND, and ``SetStrLen``
  writes a masked length.
- ``IsUniQual`` tests stay in the code. Their tagged bodies do not
  run, but the branches are there.
- ``Var()`` tests two bits instead of one. ``F_UniQual`` is
  (:ref:`section 2.1 <sec-bits>`) the same bit as ``F_Var``, so a
  variable is recognized by ``F_Nqual`` and ``F_Var`` together.
- Every ``||`` calls ``uq_concat_propagate``, which returns at once
  when neither operand is tagged.

A tagged argument to ``map()`` is handled out of line, so a ``map()``
of untagged strings sets up no extra descriptors.

.. _sec-utf8-bench:

10.3 UTF-8 text: tagged versus bytes
------------------------------------

``tests/bench/strutf8/`` runs each operation on Arabic text: a
24-character sentence (44 bytes) repeated. Both runs use the same
interpreter built with ``--enable-unicode``. In the tagged run the
literals are tagged, one character per codepoint; in the bytes run
the programs are translated with ``unicon -b``, so the same bytes stay
untagged, one character per byte, and the cset literals are byte
csets. A tagged pass steps over 24 characters where a byte pass steps
over 44, so the last column compares time per pass (or per
operation), not per character. CPU milliseconds, mean of three runs.

.. list-table::
   :header-rows: 1

   * - program
     - n
     - tagged
     - bytes
     - tagged / bytes
   * - ``*s``
     - 100,000,000
     - 2952
     - 2935
     - 1.0
   * - ``s[i]``
     - 40,000
     - 1909
     - 3089
     - 0.6
   * - ``s[i:j]``
     - 10,000,000
     - 1586
     - 844
     - 1.9
   * - ``a || b``
     - 20,000,000
     - 1003
     - 963
     - 1.0
   * - ``!s``
     - 4,000
     - 3136
     - 5474
     - 0.6
   * - ``find()``
     - 100,000
     - 4208
     - 3184
     - 1.3
   * - ``upto()``
     - 1,000
     - 164
     - 290
     - 0.6
   * - cset ``++ ** --``
     - 3,000,000
     - 1195
     - 599
     - 2.0
   * - ``reverse()``
     - 1,000,000
     - 745
     - 343
     - 2.2
   * - ``move(1)``
     - 4,000
     - 1829
     - 2801
     - 0.7
   * - ``tab(&pos+1)``
     - 4,000
     - 2411
     - 3608
     - 0.7
   * - ``tab(many(c))``
     - 6,000
     - 1487
     - 863
     - 1.7

Where the tagged string's codepoint count is cached and nothing needs
a byte offset, tagged text costs what bytes cost: ``*s`` and ``||``.
``s[i]``, ``!s``, ``upto()``, ``move()`` and ``tab()`` are faster on
tagged text because they take one step per character, not per byte,
and the position cache (:ref:`section 9.5 <sec-poscache>`) carries the
byte offset from one access to the next. ``s[i:j]`` walks to both
ends of the section and then scans the section to decide its tag, and
``find()`` steps one character at a time to compare at each character
boundary, so they cost more than bytes. ``many()`` tests each
character by codepoint (1.7), the cset operations work on codepoint
ranges as well as the bitmap (2.0), and ``reverse()`` finds the width
of each character and copies it as a unit where the byte version
copies single bytes (2.2).

These numbers depend on the cached count. A tagged literal gets its
count the first time it runs (:ref:`section 3.1 <sec-compile>`), and
strings built from it, such as ``repl()`` of it, carry the count on.
A tagged string with no count makes ``*s`` walk the whole string on
every call: on the 17,600-byte string here, about 1,000 times slower
than the cached count.

.. _sec-coverage:

Appendix: test coverage
=======================

Automated tests specific to this feature live under
``tests/unicode/``, one program per concern (``size``, ``subsc``,
``subsc_loop``, ``concat``, ``convert``, ``scan``, ``section``,
``bang``, ``many``, ``match``, ``find``, ``reverse``, ``strfuncs``,
``scanfns``, ``file_i``, ``pipe_i``, ``socket_i``, ``attrib_i``,
``malformed``, ``edges``, ``bytes``, ``bytelits``, ``libbytes``,
``poscache``, ``patterns``, ``regex``, ``upackage``, the ``cset_*``
programs, plus ``ascii_*``, ``languages`` and ``scripts``). A build
without the feature runs only ``nounicode``, which checks the message
of the ``unicode`` package. Compiled with ``iconc``, it
runs every program except ``cset_compl``, which calls ``display()``;
a compiled program has ``display()`` only when it is compiled with
``-fd``.
``tests/lib/jsonutf8`` and ``tests/ulsp`` run the JSON writer on
tagged text. ``tests/general/Makefile`` excludes the ``utf8`` and
``utf8_ovld`` tests of the ``UTF8`` library
(:ref:`section 9.6 <sec-limits>`) when the feature is enabled.

References
==========

.. bibliography:: utr25.bib
