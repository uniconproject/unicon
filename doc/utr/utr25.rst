:title: Native Unicode Support in the Unicon Runtime
:author: Jafar Al-Gharaibeh
:trnumber: 25
:date: August 2026
:copyright: 2026, Jafar Al-Gharaibeh
:abstract: Unicon strings historically have no concept of Unicode: a
   string is a byte sequence, and operations like subscripting,
   length, and concatenation operate on bytes. This report describes a
   native implementation that gives strings UTF-8 awareness while
   preserving byte-for-byte performance and memory layout for content
   that is pure ASCII. The approach -- tagging a string's existing
   descriptor rather than introducing a new allocated representation --
   is the tagged-qualifier design. The report covers the bit-level
   representation, compile-time and I/O tagging, Unicode-aware
   operations, the language API, examples, remaining work, and
   measurements against Unicon without the feature.
:keywords: Unicon, Unicode, UTF-8, strings, runtime, technical report.
:docclass: report

.. _sec-intro:

1. Introduction
===============

This report describes native Unicode support in the Unicon
runtime: how a string is tagged, how literals and I/O become tagged,
which operations interpret positions as codepoints, and what is still
byte-oriented. It is formatted as a Unicon Technical Report
:cite:`Jeffery:UTR15`. :ref:`section 8 <sec-examples>` collects short
programs by operation. Automated tests live under ``tests/unicode/``.
:ref:`Section 10 <sec-perf>` records interpreter timings.

The feature is optional and off by default. A 64-bit build configured
with ``--enable-unicode`` reports ``Unicode`` in ``&features``. On
32-bit, or without that switch, the tag macros are no-ops and the
suite is skipped. Reads stay untagged unless the program asks:
``unicode(s)`` tags a value on demand; ``open(..., "i")`` tags
subsequent reads on that handle. Mode ``i`` is international (input as
text); ``u`` is already untranslated. Details are in
:ref:`section 6 <sec-io>`.

.. _sec-term:

1.1 Terminology: Unicode vs. UTF-8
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
(untagged) string is a byte string. ``type()`` stays ``"string"`` for
both views. The inverse of ``unicode(s)``, and the difference between
a content test and a tag test, are in :ref:`section 7 <sec-api>`.

The runtime names the tag ``F_UniQual`` / ``IsUniQual``. The class
library ``UTF8``/``UTF8Set`` is a separate, byte-walking encoding
layer. Native support is the Unicode view of those same bytes.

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
string's representation.

.. _sec-bits:

2.1 Bit layout
--------------

Available on 64-bit builds (``WordBits == 64``) when compiled with
``UniconUnicode`` defined (``./configure --enable-unicode``). With the
feature disabled, every macro described below reduces to today's
unmodified behavior, so no call site needs its own conditional
compilation.

.. code-block:: text

   bit 63       F_Nqual        (existing -- qualifier vs. typed value)
   bit 62       F_UniQual      (this string is UTF-8-tagged)
   bits 32-61   cp_count       (30 bits, cached codepoint count)
   bits 0-31    byte length    (32 bits, ~4.3 GB maximum)

Byte length keeps a full 32 bits. Unlike the codepoint count, it has
no fallback: Unicon strings are not null-terminated, so if the true
length does not fit, there is nothing to recover it from. The
codepoint count can always be recomputed by walking the string, so it
takes whatever bits remain. In practice that is generous -- the
sentinel (see below) is reached only by a string near the 4.3 GB
byte-length limit that is almost entirely single-byte, which would not
be UTF-8-tagged in ordinary use.

The remaining bits hold a cached *codepoint count*, so ``*s`` is
constant-time. The other use of those bits would be a cached *scan
position*: a (codepoint index, byte offset) pair for the last lookup,
so a nearby subscript can resume without walking from the start. A
count helps every size query; there is no cheaper way to answer how
many codepoints a string has. A cached position helps only when a
string is subscripted repeatedly and nontrivially. Direct measurement
showed that for short strings accessed a few times, walking from the
start is already competitive with maintaining an index. Typical Unicon
strings are short-lived tokens -- parsed, compared, and discarded --
so the bits go to the count. The last position is kept outside the
descriptor instead, one per thread (:ref:`section 9 <sec-status>`).

A packed-position layout on the same budget (14-bit codepoint index
and 16-bit byte offset) was benchmarked and matched a fully allocated
index to within a few percent up to roughly sixteen thousand
codepoints. The bits still went to the count. The packed-position
layout remains a possible later change (:ref:`section 9
<sec-status>`).

.. _sec-macros:

2.2 Core macros
---------------

Defined in ``src/h/rmacros.h``:

.. code-block:: c

   StrLen(q)         /* byte length, masked to exclude tag/count bits */
   SetStrLen(q,n)    /* sets byte length; see section 2.3 for why this clears
                        rather than preserves the other fields */
   MakeStr(s,n,dp)   /* StrLoc(*dp) = s; SetStrLen(*dp, n) -- preferred
                        constructor for a fresh string descriptor */
   IsUniQual(d)      /* tests the UTF-8 tag */
   SetUniQual(d)     /* sets the UTF-8 tag */
   CpCount(q)        /* reads the cached codepoint count, or the sentinel
                        value 0 if none is cached */
   SetCpCount(q,n)   /* sets the cached codepoint count */

``MakeStr`` is the preferred way to fill a new string descriptor: it
sets the pointer and then the length in one step, so call sites share
one order. ``StrLoc`` and ``SetStrLen`` update different words of the
descriptor, so swapping those two alone does not affect the tag; the
ordering that matters for Unicode is still
``SetStrLen`` / ``MakeStr``, then ``SetUniQual``, then ``SetCpCount``
(:ref:`section 2.3 <sec-strlen>`). ``AsgnCStr`` is the C-string
specialization of the same pattern.

Shared helpers implement UTF-8 decoding logic used throughout
the runtime:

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

``uq_char_width`` treats a malformed lead byte, a sequence cut short
by the end of the string, and a sequence whose continuation bytes are
not ``10xxxxxx`` as a one-byte unit; ``uq_scan``, ``uq_seek_cp`` and
every codepoint walk use it, so no walk reads past the end of a
string. They continue rather than raising an error; this lenient
behavior is specific to
internal scanning and is distinct from the strict validation applied
by ``uord()`` (:ref:`section 4 <sec-uchar>`). I/O uses the same scan
through ``UqMaybeTagRead(s, status)``, which tags a just-read string
when ``Fs_Unicode`` is set on the handle (:ref:`section 6 <sec-io>`).

.. _sec-strlen:

2.3 ``StrLen`` masking and ``SetStrLen`` overwrite semantics
------------------------------------------------------------

``StrLen`` unconditionally masks out the tag and count bits before
returning a byte length. This has to be unconditional rather than
applied only where Unicode-awareness is expected, because a tagged
string can reach any code path that handles strings generically --
``write()``, list and table operations, anything treating a string as
an opaque byte sequence -- and any of those reading the raw, unmasked
word would compute an incorrect length.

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
matters: compute the combined length with ``SetStrLen``, then decide
whether to tag. Setting the tag first, relying on an earlier
whole-descriptor copy, fails because the subsequent ``SetStrLen``
clears whatever the copy carried.

.. _sec-promo:

3. Promotion: how a string becomes tagged
=========================================

A string literal's bytes are fixed at compile time. ``icont`` scans
the literal once and encodes the result in the compiled program, so
loading and executing never re-examines those bytes to decide whether
they are Unicode content.

Tagging a literal is compile-time only; the runtime does not scan
literals. A first-use scan cannot tell "this literal is untagged
because a Unicode-aware ``icont`` found it to be pure ASCII" from
"this literal is untagged because the compiler knew nothing about
tagging" -- both are an unset tag bit. A scan keyed on "not yet
tagged" would therefore walk every literal in every program on first
execution, including the common case a current ``icont`` already
classified at compile time. Old icode simply runs with every
literal untagged, the same as a build without the feature.
Recompilation with a current ``icont`` is how literals become tagged.

``icont -b``, and ``unicon -b``, which passes it on, turn literal
tagging off for the files they translate. Every string literal stays a
byte string and every cset literal a byte cset, exactly as in a build
without the feature. The choice is recorded with each literal in the
``.u`` file, so a file translated with ``-b`` keeps byte literals when
it is linked with files that were not. Strings read in ``i`` mode and
the results of ``unicode()`` are still tagged.

.. _sec-compile:

3.1 Compile-time tagging
------------------------

``src/icont/tsym.c``'s ``putlit`` registers each literal during
compilation. It scans a string literal's already-decoded bytes
(escapes have already been resolved) and sets ``F_UniQualLit``,
defined in ``src/icont/tsym.h`` and ``src/icont/link.h``. That flag
occupies the bit immediately above the four existing literal-type
flags (``F_IntLit``, ``F_RealLit``, ``F_StrLit``, ``F_CsetLit``). It
is a compiler flag, not the runtime's ``F_UniQual`` bit.

The flag travels through the compiler's intermediate representation
the same way the other literal-type flags do; the format is
unchanged. At final code emission (``src/icont/lcode.c``'s
``uniquallen``), if the flag is set, ``F_UniQual`` is written into the
length value in the compiled program. The interpreter's
literal-loading instruction (``Op_Str`` in ``src/runtime/interp.r``)
loads that value as-is, including on the instruction's existing
self-patch that rewrites itself after first use to skip recomputing
the literal's address. The tag is already correct in the bytecode the
first time it is read.

The tagged length is 64 bits wide. The compiler's existing length
representation is 32 bits (``int``) in two places: the parameter to
the function that emits the final instruction, and the symbol-table
field that holds a literal's length. Writing a 64-bit tagged value
through either as originally typed would silently truncate it. Only
the emit-function parameter is widened, at the point the tagged value
is constructed. The symbol-table field and the intermediate file
format stay 32-bit; widening the field would have required changing
that file's text serialization.

Compile-time tagging encodes the UTF-8 tag but not a cached codepoint
count, which would need the same width change. The interpreter fills
the count in instead: the first time a tagged literal is pushed, the
``Op_Str`` handler counts its codepoints and writes the count into the
instruction's length word, in the same step that rewrites the
instruction to ``Op_Astr``. Every later push of that literal carries
the count, and so do strings built from it, such as ``repl()`` of it.
Untagged literals are not scanned, so ASCII-only programs pay nothing.

.. _sec-uchar:

4. ``uchar()`` and ``uord()``: Unicode-aware character conversion
=================================================================

Unicon's existing ``char()`` and ``ord()`` functions convert between
an integer ordinal and a single-character string. Both are strictly
byte-oriented: ``char(i)`` accepts only ``0 <= i <= 255`` and produces a
single-byte string; ``ord(s)`` accepts only a string of exactly one
byte. They stay that way. Existing code depends on byte behavior for
purposes unrelated to Unicode text -- base-256 encodings and lookup
tables indexed by raw byte value among them.

Two new functions provide Unicode-aware equivalents:

- ``uchar(i)`` accepts any Unicode scalar value
  (``0 <= i <= 0x10FFFF``, excluding the surrogate range
  ``0xD800``-``0xDFFF``, which are not valid standalone Unicode scalar
  values) and returns its UTF-8 encoding as a string, tagged when the
  encoding is genuinely multi-byte.
- ``uord(s)`` accepts a string and returns its codepoint value,
  requiring that ``s`` consist of exactly one well-formed UTF-8
  encoded codepoint -- correct length for its lead byte, correctly
  formed continuation bytes, no overlong encoding, and no surrogate
  value. Unlike the lenient byte-width detection used internally for
  scanning (:ref:`section 2.2 <sec-macros>`), ``uord()`` is strict:
  malformed or wrong-length input raises a runtime error rather than
  failing silently, matching the convention already used by ``ord()``
  for its own precondition violations.

Both are registered as ordinary built-in functions
(``src/h/fdefs.h``) and implemented in ``src/runtime/fmisc.r``
alongside ``char()`` and ``ord()``. ``uord(uchar(i)) = i`` holds
across the Basic Multilingual Plane and the supplementary planes,
including four-byte-encoded codepoints.

.. _sec-concat:

5. Concatenation
================

The ``||`` operator (``src/runtime/ocat.r``) has three internal
implementation paths, corresponding to different memory-layout
optimizations (zero-copy when operands are already adjacent in string
space, in-place extension when the left operand is the most recently
allocated string, and a general copying path otherwise). All three
propagate both the UTF-8 tag and the cached codepoint count to their
result: the tag is set if either operand is tagged; the codepoint
count is computed as the sum of each operand's contribution, where a
tagged operand contributes its cached count if one is available. An
untagged operand has no known count: ``char()`` bytes and reads
without ``i`` can hold UTF-8, which the tagged result counts by
codepoint, so its byte length cannot stand in. A side with no known
count that is at most ``UqConcatScanMax`` bytes (4096) is walked. If
the right operand starts with a continuation byte, it may complete a
sequence cut short at the end of the left one, so the counts are not
added and the result is left uncounted. If a count is still unavailable
afterwards, the result's count is left uncached rather than guessed,
and a subsequent size query on the result falls back to a full scan.

Per :ref:`section 2.3 <sec-strlen>`, all three paths must apply
tagging after computing the result length via ``SetStrLen``, not
before.

.. _sec-io:

6. Unscanned input: files and sockets
==================================================

Data arriving through ``read()``, ``reads()``, and equivalent socket
operations is not scanned or tagged automatically, regardless of
content. Read operations process new bytes on every call, with no
repeated-execution structure to amortize a scan against. A mandatory
scan would charge every I/O call in every program, whether or not the
data ever contains non-ASCII. Measured in isolation, a combined
copy-and-scan was roughly sixteen times slower than copy-only at a
typical line-read size (128 bytes), and remained an order of magnitude
or more slower from tens of bytes to several kilobytes: a modern
``memcpy`` is substantially better optimized than an equivalent
scanning loop. ASCII content should not pay that cost, so reads stay
copy-only unless the program asks for tagging.

That choice matters for concatenation
(:ref:`section 5 <sec-concat>`). Every operation that examines the tag
treats an untagged string as pure ASCII; codepoint-count propagation
on ``||`` is the exception and walks a short untagged side
(:ref:`section 5 <sec-concat>`). That holds for every string the runtime
produces internally. It does not hold for external UTF-8 that was
never scanned. A program that reads such content and uses
Unicode-aware operations without tagging first sees byte-oriented
results -- no data is lost or corrupted, but the view is not Unicode
until one of the mechanisms below tags it.

Three mechanisms tag content when the program wants it:

- **``unicode(s)``** (``src/runtime/omisc.r``), an explicit, on-demand
  function. If ``s`` is untagged, it is scanned; if the scan finds
  non-ASCII content, the result is tagged and its codepoint count
  cached. If ``s`` is already tagged but has no cached count (the
  common case for a compile-time-tagged literal, :ref:`section 3.1
  <sec-compile>`), the count is computed and cached. If ``s`` is pure
  ASCII, it is returned unchanged. ``string(s)`` is not the inverse;
  see :ref:`section 7 <sec-api>`.
- **The ``i`` mode character to ``open()``** (international / input as
  text), which sets ``Fs_Unicode`` (file-status bit ``0100000000`` in
  ``src/h/rmacros.h``) on the handle.
  Subsequent ``read()`` / ``reads()`` calls then run
  ``UqMaybeTagRead`` and tag their results when the payload is
  multi-byte. This is implemented at the file, socket, messaging, and
  SSH channel return points :cite:`AlGharaibeh:UTR26`.
  Pseudo-terminal *reads* will tag if the bit is set; ``open()``
  itself still cannot carry ``i`` onto a pty handle
  (:ref:`section 9 <sec-status>`). SFTP open rewrites the status word
  and likewise drops the bit. ``u`` remains untranslated; a different
  unused letter is still an open question.
- **A global default** for ``open()`` when the caller omits a mode is
  not implemented.

Adding a new file-status flag to ``open()``'s mode-character parsing
is not enough to make the flag usable on every connection type.
Socket and messaging connections are each validated against an
explicit allowlist of permitted flag combinations
(``src/runtime/fsys.r``, ``if (status & ~(...)) runerr(...)``),
independent of the character-parsing switch, so a new flag must be
added to each relevant allowlist or it is silently rejected for that
connection type. Paths that *assign* ``status`` rather than ``|=``
it -- SFTP and the pty identity check -- must also preserve
``Fs_Unicode``, or the mode character is a no-op even though parsing
accepted it.

.. _sec-api:

7. Language API: views, conversion, and tests
=============================================

``type()`` is ``"string"`` for both views. There is no ``"unicode"``
type: ``type(x) == "string"``, and ``||`` / ``string()`` treat tagged
values as strings. ASCII is never tagged -- ``unicode("hello")`` is a
no-op -- and on ASCII, ``*s``, ``s[i]``, and scanning already match
the text view.

``unicode(s)`` is the text view: ``*`` and ``[]`` are codepoints.
``bytes(s)`` is its inverse, the byte view: the same UTF-8 bytes with
the tag cleared (a descriptor copy plus ``SetStrLen``, no allocation),
so ``*`` and ``[]`` mean bytes. Like ``unicode()``, it converts its
argument as ``string()`` does, so ``bytes(2026)`` is ``"2026"``. Both
exist only in a Unicode build. ``string()`` is not the inverse
(:ref:`section 7.1 <sec-string>`).

Library code that walks the bytes of what it is given, such as the
JSON and YAML writers in ``uni/lib``, calls ``bytes()`` inside
``$ifdef _UNICODE``. It reaches the builtin as ``proc("bytes", 0)``,
so a program's own procedure named ``bytes`` does not replace it.

.. _sec-string:

7.1 ``string()`` is not the inverse
-----------------------------------

``string(x)`` converts to string or fails. On a string it is
identity, including the tag. ``string(a, b, ...)`` concatenates and
keeps the tag, the same as ``||``. That identity matters:
``s := string(x) | fail`` is the usual coerce, used in
``uni/lib/format.icn``, GUI text fields, XML ``string(e)``, and the
IPL. Stripping the tag would make later ``*`` / ``[]`` byte-oriented
on ``"café"``. ``if string(x) then`` would still succeed as a type
test if the tag were dropped; ``if s := string(x) then`` would bind
the byte view.

The inverse is named for the view it gives, as ``unicode()`` is:
``unicode(s)`` reads ``s`` as text and ``bytes(s)`` reads it as bytes.
``utf8(s)`` would read as encode, the opposite of ``unicode(s)``, and
names like ``bytestr(s)`` read as a C type. With the inverse, a
builtin ``isunicode(s)`` is unnecessary; see
:ref:`section 7.2 <sec-tests>`.

.. _sec-tests:

7.2 Content test vs. tag test
-----------------------------

A string has two independent properties: whether its payload contains
non-ASCII UTF-8, and whether this descriptor is currently tagged.
Untagged café bytes from a file and a tagged café literal can have
the same bytes; only the bit differs.

.. list-table::
   :header-rows: 1

   * - Question
     - isunicode (content)
     - istagged (descriptor)
   * - Asks
     - text view ~= byte view?
     - is ``F_UniQual`` set on this value?
   * - Form
     - ``*unicode(s) ~= *bytes(s)``
     - must read the bit; no derived form
   * - ``*unicode(s)``
     - codepoints (bytes if ASCII)
     -
   * - ``*bytes(s)``
     - always bytes
     -

.. list-table::
   :header-rows: 1

   * - ``s``
     - ``*unicode(s)``
     - ``*bytes(s)``
     - content ``~=``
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
   * - café bytes, no ``i``
     - 4
     - 5
     - yes
     - no

The last two rows have the same ``*`` comparison and a different tag.
A content test is not a tag test. Inverse plus ``*`` answers the
content question. A tag predicate is needed only if a program must
ask "am I in the text view?" without assigning ``unicode(s)``.

.. _sec-csets:

7.3 Character sets
------------------

A cset in the Unicode build holds codepoints, not only bytes. The
block keeps the 256-bit bitmap for 0-255 where it always was and adds
a tag word, a range count, and a sorted list of codepoint ranges for
members above 255. The ranges are disjoint and never adjacent, so a
set of members has exactly one form. The block has no pointers, so
the collector only needs its size, which it reads from the block the
way it does for a large integer. Because the layout changes, icode
from a Unicode build has its own version string.

The tag (``Cs_Uni``) decides how a cset is presented, not what it
contains. An untagged cset presents its bitmap as bytes, exactly as
before. A tagged cset presents all its members in ascending codepoint
order as UTF-8: ``*c`` counts them, and ``!c``, ``?c``, ``c[i]``,
``string(c)``, and ``image(c)`` go by character. Converting a tagged
cset gives a string that is tagged if any member is above 127. A
tagged cset that holds more than half of all codepoints images as the
complement of its non-members, ``~unicode('...')``, which evaluates
back to the same cset.

A cset becomes tagged in five ways:

- ``cset(s)``, or any implicit conversion, of a tagged string that
  holds at least one well-formed multi-byte UTF-8 sequence, the same
  rule as for literals. Each character becomes a member; a stray byte
  becomes the member with its byte value. A string whose only high
  bytes are stray, such as the event codes in ``evdefs.icn``
  (``"\243"``), gives a byte cset, as before.
- A cset literal that holds at least one well-formed multi-byte UTF-8
  sequence, decoded by ``icont`` the same way (stray bytes by byte
  value). Any other literal is a byte cset, as before. Since the
  decision is made on the bytes, ``'\xc3\xa9'`` written with escapes
  reads the same as a typed ``'é'``. A file translated with ``-b`` has only
  byte cset literals (:ref:`section 3 <sec-promo>`).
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
256-character complement, as before, and ``&cset`` is unchanged, so
existing programs see no difference. ``~' '`` therefore has 255
members and matches no character above 255 on tagged text, while
``~unicode(' ')`` has 1,114,111 and matches every character but a
space.

Membership depends on the subject, not on the cset's tag. On an
untagged string every byte is tested in the bitmap, as before, so a
cset built from UTF-8 bytes still matches those bytes. On a tagged
string every character is tested once: a one-byte character, stray
bytes included, by its byte value; a multi-byte character by its
codepoint, in the bitmap below 256 and in the ranges above. The
bitmap therefore has a Latin-1 view on tagged text: bit E9 is
``é``, as ``char(233)`` and ``uord("é")`` already say. A sequence
that decodes above U+10FFFF is a member of nothing. ``any``,
``upto``, ``many``, ``bal``, ``trim``, and ``member`` all use this
test.

``===`` compares the members and ignores the tag, as for strings, so
``unicode('abc') === 'abc'`` and a set or table finds a cset by its
members. ``sort`` orders csets by their member sequences. Hashing is
unchanged.

Not covered: string-scanning patterns still test bytes. Programs
compiled with ``iconc`` tag neither strings nor csets, so their csets
stay byte csets.

.. _sec-examples:

8. Examples
===========

These examples assume a Unicon build with ``Unicode`` in
``&features``. Non-ASCII literals are tagged at compile time, so
``"café"`` already has a text view: ``*s`` and ``s[i]`` are
codepoints. The programs under ``tests/unicode/`` are the
executable form of this section; ``languages.icn`` is a longer
script sample.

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
---------------------------------------------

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

``string(a, b, ...)`` concatenates too and **keeps** the tag, the
same as ``||``. It is not a byte-view switch
(:ref:`section 7.1 <sec-string>`).

.. _sec-ex-scan:

8.4 Scanning
------------

On a tagged subject, ``move``, ``tab``, and ``pos`` use
codepoint positions:

.. code-block:: unicon

   procedure main()
      &subject := "café naïve"
      &pos := 1
      write(move(4))
      &pos := 1
      write(tab(5))
      &pos := 1
      write(pos(1))
   end

Output::

   café
   café
   1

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
view. The two disagree exactly when the payload is multi-byte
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

``string(s)`` on ``"café"`` also keeps the tag: ``*string(s) = *s``.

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

.. _sec-status:

9. Status and future work
=========================

The following are Unicode-aware. Subscripting (``s[i]``) and section
extraction (``s[i:j]``) tag the result only when the extracted range
is genuinely multi-byte, not merely because the source was tagged -- a
slice of a tagged string can itself be ASCII. Extraction from a named
variable uses a separate path (``src/runtime/cnv.r``'s trapped
substring variable) that applies the same rule. Element generation
(``!s``) and random selection (``?s``) yield one complete UTF-8
character on a tagged string, matching ``s[i]``. Substring assignment
(``s[i] := x`` and ``s[i:j] := x``) uses the same trapped-variable
mechanism; the result's tag and codepoint count are recomputed by
scanning the assembled string rather than inheriting either the prefix
or the suffix tag. ``move``, ``tab``, and ``pos`` interpret positions
as codepoints for a tagged ``&subject``; ``cvpos`` already treats
units abstractly, so only the conversion from abstract position to
byte offset needed a tagged branch. The substring ``move`` or ``tab``
returns is tagged, with its count, when it holds a multi-byte
character. ``*s``, ``||``, ``unicode()``,
``uchar()``, and ``uord()`` are as described above.

``many``, ``any``, ``upto``, ``bal``, and ``trim`` walk a tagged
string by codepoint, so the positions they take and return are
codepoint-based. Each character is tested against the cset by its
codepoint (:ref:`section 7.3 <sec-csets>`), so ``tab(many('абв'))``
works on Cyrillic text. A multi-byte character is never matched by the
raw byte values of its encoding, so continuation bytes are never
treated as independent characters and ``trim`` never cuts inside a
character.

``find`` and ``match`` compare strings, not csets. The internal
byte comparison is unchanged: UTF-8 is self-synchronizing, so an
exact byte match that begins and ends at codepoint boundaries is
already a codepoint-level match. A match that would end inside a
multi-byte codepoint of the subject is rejected, so ``find("\xc3",
"é")`` fails. Bounds and returned positions mean codepoints for a
tagged subject, and, as in Icon, the default starting position is
``&pos`` when the subject defaults to ``&subject``. ``find``, as a
generator, walks one codepoint at a time and tests the byte comparison
at each codepoint boundary, including the last one, so ``find("", s)``
generates ``*s + 1`` positions. ``=s`` and assignment to ``&pos`` also
count codepoints on a tagged ``&subject``.

Table and set key equality, lookup, and membership ignore the tag.
Hashing and equality use ``StrLen``-masked byte content
(:ref:`section 2.3 <sec-strlen>`), so a tagged literal, a
byte-identical untagged string from a file, and a string tagged with
``unicode()`` compare equal and are interchangeable as keys.

``reverse`` cannot be a byte-for-byte reversal: that is correct for
ASCII but breaks the lead-byte/continuation-byte structure of
multi-byte UTF-8. The implementation reverses codepoint order while
leaving each codepoint's own bytes intact, walking the source forward
one codepoint at a time and writing each into the result from the
end. ``reverse(reverse(s)) = s`` holds byte for byte on valid UTF-8.
A malformed byte counts as one character, so a reversal can bring
stray bytes together into a valid sequence: a tagged ``"é\xa9\xc3"``
(three characters) reverses to ``"éé"``, which reverses to itself.

``left``, ``right``, ``center``, ``repl``, ``detab``, ``entab``, and
``map`` count codepoints on a tagged string. Widths, truncation, and
padding are in codepoints, and a pad string is repeated character by
character, so ``left("a", 4, "·")`` is four characters of valid UTF-8.
``detab`` and ``entab`` count each codepoint as one column; display
width (wide East Asian characters, combining marks) is not considered.
``map`` pairs the second and third arguments by codepoint, so their
codepoint counts must be equal (error 208 otherwise), and a later
duplicate in the second argument overrides an earlier one, as with
bytes. ``map(s)`` with no other arguments still maps only ASCII
letters; Unicode case mapping needs the Unicode case tables. A result
is tagged only if it contains a multi-byte codepoint. Comparison
(``==``, ``<<``) and ``sort`` need no change: UTF-8 byte order is
codepoint order.

**Long strings under repeated access.** Each thread remembers the
last tagged string it counted or sought in: its codepoint count, and
the last codepoint and byte offset found (``uq_count`` and
``uq_seek_pos`` in ``src/runtime/fstr.r``). A seek walks from the
nearest of the start, that position and, when the count is known, the
end, forward or back. Scanning moves ``&pos`` a little at a time, and
a loop over ``s[i]`` or ``s[i:j]`` steps by one, so each walks every
character once and a pass costs time proportional to the length of
the string (:ref:`section 10.3 <sec-utf8-bench>`). A string with no
cached count, such as one read in ``i`` mode, is counted once. The
cache holds one string per thread: alternating between two long
strings, or jumping at random within one, still walks the distance
between positions. ``!s`` carries its own byte offset from one
character to the next and does not use the cache. The remembered
string must not change under the cache, so a cset converted into a
temporary buffer for ``c[i]`` is walked from the start instead.

Isolated benchmarks of the walk-versus-index algorithms (not the
interpreter), on a 100,000-codepoint string with mixed single- and
multi-byte content, comparing a no-cache walk against a single-entry
position cache plus a bucketed index:

.. list-table::
   :header-rows: 1

   * - access pattern
     - walk (no cache)
     - indexed
     - ratio
   * - bursty, front-biased (typical tokenizer access)
     - 41.9 us
     - 0.070 us
     - ~600x
   * - sequential scan (typical tokenizing walk)
     - 245.4 us
     - 0.133 us
     - ~1,850x

The single-entry cache is the one above. A bucketed index for random
access, default bucket size 8, in a block-based representation
(tentatively ``struct b_unistr``), was benchmarked and not
implemented. The open question is the trigger: when to promote a
tagged string into that structure. A length-based threshold does not
work; observed access cost during use is the more promising trigger.
An optional argument to ``unicode()`` could also request the indexed
form when the program already knows its access pattern.

**A tag test.** ``bytes()`` is the inverse of ``unicode()``
(:ref:`section 7 <sec-api>`), and the content test is derived from
the two with ``*``. A test of the tag itself has no derived form and
is not provided; no use for it has come up yet.

**Character sets.** Csets hold codepoints in the Unicode build
(:ref:`section 7.3 <sec-csets>`). Still open: string-scanning patterns
test bytes, and ``iconc``-compiled programs have no tagging at all.

**Pseudo-terminal ``open()``** still cannot carry ``i``. A pty is
recognized by an exact status match (``Fs_Pipe | Fs_Read | Fs_Write``);
adding ``Fs_Unicode`` makes the match fail and the later pipe
allowlist rejects the combination (error 209). Even if the match were
widened, the pty branch then overwrites ``status`` with
``Fs_Pty | Fs_Read | Fs_Write``, dropping the bit. The ``read()`` /
``reads()`` pty paths already call ``UqMaybeTagRead``; the missing
piece is preserving the flag through ``open()``.

**SFTP ``open()``** :cite:`AlGharaibeh:UTR26` has the same overwrite
shape: after a successful SFTP open it assigns ``status = Fs_SSH |
...``, which drops ``Fs_Unicode``. Ordinary SSH channels use ``|=``
and keep the bit, so ``open(..., "hi")`` tags channel reads but
``open(..., "hsi")`` currently cannot.

**Existing UTF-8 support in the standard library and tools.**
``uni/lib/utf8.icn`` :cite:`Unicon:utf8lib` walks strings
byte-by-byte under the assumption that indexing is always
byte-oriented. That is no longer safe for a tagged string, where
indexing is codepoint-oriented. The library's tests are excluded from
the suite when the feature is enabled (``tests/general/Makefile``,
conditioned on ``unicode`` in ``&features``). The library still
provides scanning primitives with no native equivalent, and remains
usable when native tagging is off. Reconciling the two is unresolved;
calling ``bytes()`` on its input, as the JSON and YAML writers now do
(:ref:`section 7 <sec-api>`), is one way to keep it byte-oriented. uscribe hit the
same assumption in its LaTeX Unicode map: keys written as UTF-8
literals became tagged, so ``move(*fromStr)`` skipped one codepoint
and left leftover bytes for ``pdflatex``. That map is now built from
``char()`` bytes so the keys stay untagged; other byte-oriented
scanners in the tree may need the same treatment.

.. _sec-perf:

10. Performance
===============

:ref:`Section 2 <sec-design>` requires that pure ASCII keep the
historic string cost. :ref:`Section 10.1 <sec-bench-suite>` compares
Unicon master with this implementation built with ``--enable-unicode``.
:ref:`Section 10.2 <sec-ascii-bench>` isolates ASCII string and cset
operations with the feature compiled out versus compiled in.
:ref:`Section 10.3 <sec-utf8-bench>` measures what tagged text costs
against the same bytes left untagged.

All three ran on one 64-bit Linux host (Intel Xeon, 4 cores,
2.7 GHz, gcc 13.3.0), on master at ``a3004362`` and this branch
rebased onto it. Instruction counts are from ``valgrind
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
     - master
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
     - -6.2%
   * - queens
     - 0.716
     - 0.736
     - +2.8%
   * - rsg
     - 0.749
     - 0.770
     - +2.7%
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
     - -3.1%
   * - n-body
     - 0.681
     - 0.651
     - -4.5%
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
     - +2.9%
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
  AMD Ryzen 9 9950X, an earlier run of this comparison put ``deal``
  at -1.1%.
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
program. The two interpreters are this implementation without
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
     - +4%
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
difference is several times the instruction difference. An earlier
run on macOS arm64 (clang 21) put every program in this suite within
3%, with ``s[i]`` at +1% and ``!s`` at 0%.

None of the extra instructions walk UTF-8: untagged ASCII never
takes a tagged branch. They come from work that rtt deletes from the
off-build:

- ``StrLen`` is ``(q).dword & ByteLenMask`` rather than the historic
  dword, so every length read pays an extra AND, and ``SetStrLen``
  writes a masked length.
- ``IsUniQual`` tests stay in the code. Their tagged bodies do not
  run, but the branches are there.
- ``Var()`` tests two bits instead of one. ``F_UniQual`` is bit 62
  (:ref:`section 2.1 <sec-bits>`), the same bit as ``F_Var``, so a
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
and the position cache (:ref:`section 9 <sec-status>`) carries the
byte offset from one access to the next. ``s[i:j]`` walks to both
ends of the section and then scans the section to decide its tag, and
``find()`` steps one character at a time to compare at each character
boundary, so they cost more than bytes.
``many()`` tests each character by codepoint, and the cset operations
work on codepoint ranges, so they cost about twice as much.

Before the position cache, ``move()``, ``tab()`` and ``many()`` on a
tagged subject sought ``&pos`` from the start of the subject on every
call, so a pass over a subject of *n* characters cost time
proportional to *n* squared: on the 9,600-character subject here, 50
to 160 times as long as a byte pass, and ``s[i]`` over the same
string cost 2.2 times the byte run.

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
``scanfns``, ``file_i``, ``socket_i``, ``malformed``, ``edges``,
``bytes``, ``bytelits``, the ``cset_*`` programs, plus ``ascii_*`` and
``languages``). ``tests/lib/jsonutf8`` and ``tests/ulsp`` run the JSON
writer on tagged text.
``tests/general/Makefile`` excludes
the pre-existing ``utf8``/``utf8_ovld`` tests
(:ref:`section 9 <sec-status>`) when the feature is enabled.

References
==========

.. bibliography:: utr25.bib
