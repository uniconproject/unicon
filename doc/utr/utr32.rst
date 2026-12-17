:title: Selectable Random Number Engines in Unicon
:author: Jafar Al-Gharaibeh
:author: Don Ward
:trnumber: 32
:date: November 2026
:copyright: 2026, Jafar Al-Gharaibeh and Don Ward
:organization: Unicon Project
:contact: http://unicon.org
:abstract: Unicon's random operator ?x draws from a built-in 31-bit
   linear congruential generator whose state is the keyword &random.
   This report describes how a program selects a different generator,
   an engine, for ?x. An engine is a random-byte handle opened with
   mode "e?". Its source is a secure generator of the operating
   system, the processor or OpenSSL, the seedable generators
   splitmix64 and rabbit, or a generator that the program supplies
   as C functions in its own source. Assigning an engine to &random makes
   every ?x in the current thread draw from it, assigning an integer
   or a string seeds it, and assigning &null returns to the built-in
   generator. &random remains an integer. The report defines the
   engines, their seeding and state, the mapping from random words to
   the results of ?x, the interface for engines written in C, and the
   behavior under threads and errors.
:keywords: Unicon, random numbers, &random, random operator, PRNG,
   CSPRNG, SplitMix64, OpenSSL, foreign function interface, runtime,
   technical report.
:docclass: report

.. _sec-intro:

1. Introduction
===============

The random operator ``?x`` produces an integer in ``1..n`` for ``?n``,
a real in ``[0,1)`` for ``?0``, and a random character, element or
field of a string, cset, list, set, table or record
:cite:`Jeffery:PwU`. Every form draws from one generator. By default
that is a small generator built into the runtime, which suits games
and quick simulations but neither statistical work nor secrets
(:ref:`section 2 <sec-builtin>`).

This report describes how a program chooses the generator behind
``?x``. A generator that can be chosen is called an *engine*. An
engine is a random-byte handle of the cryptographic facilities
:cite:`AlGharaibeh:UTR27`, opened with mode ``e?``, and it is put to
work by assigning it to ``&random``:

.. code-block:: unicon

   procedure main()
      local r
      r := open("splitmix64", "e?") | stop(&errortext)
      &random := r             # ?x now draws from r
      &random := 2026          # seed r
      every 1 to 10 do writes(?6, " ")
      write(?"abcdef", " ", ?["red", "green", "blue"])
      &random := &null         # back to the built-in generator
      close(r)
   end

prints, on every run:

::

   2 6 3 1 4 4 1 2 3 3 b green

Assignment to ``&random`` does all the work. What it does depends on
the value assigned:

.. list-table:: Assignment to &random
   :header-rows: 1

   * - Assignment
     - Effect
     - Section
   * - ``&random := r``, an engine
     - Install ``r``: every ``?x`` in the current thread draws from it
     - :ref:`4 <sec-selecting>`
   * - ``&random := i``, an integer
     - Seed the generator in use with ``i``
     - :ref:`5 <sec-seeding>`
   * - ``&random := s``, a string
     - Seed the generator in use with ``s``
     - :ref:`5 <sec-seeding>`
   * - ``&random := &null``
     - Return to the built-in generator
     - :ref:`4 <sec-selecting>`

Reading ``&random`` always produces an integer. A program that never
assigns an engine to ``&random`` is unaffected by anything in this
report.

:ref:`Section 1.1 <sec-summary>` lists the changes to the language.
Sections 2 to 7 are for every user of ``?x``: the built-in generator,
the engines Unicon provides, and how ``&random`` selects, seeds and
reports them. :ref:`Section 8 <sec-custom>` is for programs that
supply an engine of their own, written in C. Sections 9 and 10 cover
threads and errors, :ref:`section 11 <sec-examples>` gives further
examples, and sections 12 and 13 state the limitations and the tests.

.. _sec-summary:

1.1 Summary of Language Changes
-------------------------------

The tables below list each language-level addition and change, with
the section that defines it. Everything else in the language is
unchanged.

.. list-table:: Keywords and operators
   :header-rows: 1

   * - Keyword or operator
     - Change
     - Section
   * - ``&random := r``
     - New: assigning an engine installs it as the generator behind
       ``?x`` in the current thread
     - :ref:`4 <sec-selecting>`
   * - ``&random := s``
     - New: a string seeds the generator in use
     - :ref:`5.1 <sec-seedforms>`
   * - ``&random := i``
     - Changed: seeds the installed engine when there is one;
       otherwise the built-in generator, as before
     - :ref:`5 <sec-seeding>`
   * - ``&random := &null``
     - New: returns to the built-in generator
     - :ref:`4 <sec-selecting>`
   * - ``&random``
     - Changed: with ``splitmix64`` or an engine that reports its
       state installed, the engine's state. Always an integer
     - :ref:`6.1 <sec-value>`
   * - ``&random[s]``
     - New: the read-only fields ``"engine"``, ``"source"``,
       ``"provider"``, ``"state"``, ``"entropy"`` and ``"op"`` of the
       installed engine
     - :ref:`4.1 <sec-randomfields>`
   * - ``?x``
     - Changed: draws from the installed engine, when there is one
     - :ref:`7 <sec-draws>`

.. list-table:: Functions
   :header-rows: 1

   * - Function
     - Change
     - Section
   * - ``open(s, "e?", ...)``
     - New mode ``e?``, the short form of mode ``e`` with
       ``op=rand``: opens an engine on source ``s``. New attributes
       ``provider=``, ``seed=``, ``entropy=`` and ``reseed=``, and an
       engine argument with the role ``"seed"`` or ``"reseed"``
     - :ref:`3.1 <sec-opening>`
   * - ``open(s, "e?", "provider=custom")``
     - New: opens an engine whose functions the program supplies in
       C
     - :ref:`8 <sec-custom>`
   * - ``read(r)``, ``reads(r, n)``
     - New on engines: random bytes. ``n`` less than 1 is run-time
       error 205
     - :ref:`3.4 <sec-handle>`
   * - ``seek(r, n)``
     - New on engines: moves the engine ``n`` bytes forward, or back
       for negative ``n``
     - :ref:`6.4 <sec-seek>`
   * - ``r[s]``
     - New on engines: the fields ``"engine"``, ``"source"``,
       ``"provider"``, ``"state"``, ``"entropy"`` and ``"op"``
     - :ref:`3.4 <sec-handle>`
   * - ``Attrib(r, ...)``
     - New on engines: ``seed=``, ``entropy=`` and ``reseed=``.
       Changed on every cryptographic handle: a setting produces the
       assigned value, and a refused setting fails and sets
       ``&errortext``
     - :ref:`3.4 <sec-handle>`
   * - ``close(r)``
     - New on engines: closes the engine. If it is installed, the next
       ``?x`` is run-time error 1316
     - :ref:`4 <sec-selecting>`

.. list-table:: Sources, providers and errors
   :header-rows: 1

   * - Item
     - Change
     - Section
   * - Sources
     - New: ``default``, ``os``, ``cpu``, ``cpuseed``, ``rdrand``,
       ``rdseed``, ``rndr``, ``rndrrs``, ``splitmix64``, ``rabbit``,
       and OpenSSL's generators such as ``ctr-drbg``, ``hash-drbg``,
       ``hmac-drbg`` and ``seed-src``
     - :ref:`3.2 <sec-sources>`
   * - Providers
     - New: ``unicon``, ``openssl``, the name of an OpenSSL provider,
       and ``custom``
     - :ref:`3.3 <sec-providers>`
   * - Threads
     - New: each thread has its own installed engine, and a new
       thread starts on its creator's engine
     - :ref:`9 <sec-threads>`
   * - Run-time errors
     - New: 1318 (random bytes unavailable), 1319 (random source
       cannot be seeded) and 1328 (random source cannot move back)
     - :ref:`10 <sec-errors>`

Procedures that bind C functions with ``$C`` are now declared
invocable, so ``proc()`` finds them by name; an engine written in C
relies on this (:ref:`section 8 <sec-custom>`).

.. _sec-terms:

1.2 Terminology
---------------

.. list-table::
   :header-rows: 1

   * - Term
     - Meaning
   * - Built-in generator
     - The linear congruential generator that ``?x`` uses when no
       engine is installed. It is not an engine
   * - Engine
     - A handle opened with mode ``e?``. It produces random bytes for
       ``reads()`` and, once installed, random words for ``?x``
   * - Source
     - What an engine draws from, named by the ``open()`` target:
       ``default``, ``os``, ``splitmix64`` and so on
   * - Install
     - Assign an engine to ``&random``, which makes it the generator
       behind ``?x`` in the current thread
       (:ref:`section 4 <sec-selecting>`)
   * - Installed engine
     - The engine most recently assigned to ``&random`` in a thread.
       A thread has at most one
   * - Generator in use
     - The installed engine, or the built-in generator when there is
       none
   * - Cryptographically secure
     - A property of a generator: given any amount of its output, no
       feasible computation predicts a later or an earlier output, or
       recovers the generator's state, with a probability better than
       chance. The property depends on the algorithm and on a seed
       that is unpredictable and kept secret
   * - Secure engine
     - An engine whose source is a cryptographically secure
       generator of the operating system, the processor or OpenSSL.
       The program cannot seed it, and its output cannot be repeated
       unless a DRBG takes a repeatable source in the ``"seed"`` role
       (:ref:`section 5.4 <sec-entropy>`). An engine that implements
       a cryptographically secure algorithm and accepts a seed, such
       as ``rabbit``, is a seedable engine: its output is as
       unpredictable as its seed is secret
   * - Seedable engine
     - An engine that accepts a seed and then produces a sequence
       determined by it: ``splitmix64``, ``rabbit`` and engines
       written in C
   * - PRNG, CSPRNG
     - Pseudorandom number generator: an algorithm whose output is
       determined by its seed. A CSPRNG is a PRNG that is
       cryptographically secure
   * - DRBG
     - Deterministic random bit generator: a CSPRNG of the kind that
       NIST SP 800-90A :cite:`NIST:SP800-90A` defines, which takes
       its seed from an entropy source and reseeds from it. OpenSSL's
       ``ctr-drbg``, ``hash-drbg`` and ``hmac-drbg`` are DRBGs
       (:ref:`section 5.4 <sec-entropy>`)
   * - TPM
     - Trusted Platform Module: a security chip, or firmware, with a
       hardware random number generator among its functions
       (:ref:`section 3.3 <sec-providers>`)
   * - Word
     - An unsigned integer of the machine's word size ``w``: 64
       bits, or 32 bits on a 32-bit build

.. _sec-builtin:

2. The Built-in Generator
=========================

The built-in generator is a linear congruential generator. Its whole
state is the integer value of ``&random``. Assigning an integer to
``&random`` seeds it, and reading ``&random`` gives its current state,
so a sequence can be replayed:

.. code-block:: unicon

   procedure main()
      local saved, x
      &random := 42
      saved := &random
      x := ?1000
      write(x, " ", &random)
      &random := saved
      write(?1000, " ", &random)
   end

prints:

::

   794 1704300376
   794 1704300376

Each thread has its own ``&random``. Its initial value comes from the
operating system (``getentropy``, ``arc4random_buf``, ``/dev/urandom``
or ``RtlGenRandom``), or from the clock if the system offers none, so
different runs draw different numbers unless the program seeds
``&random`` itself.

The generator stays the default, so a program that seeds ``&random``
with an integer and installs no engine draws the same sequences as it
always has.

The generator has two limitations. Its state is 31 bits, so it has at most
``2^31`` distinct sequences, and ``?n`` reaches at most ``2^31``
distinct values however large ``n`` is. Its low bits are weak, as in
every power-of-two linear congruential generator. It must never
produce secrets: a few outputs are enough to compute the rest.

.. _sec-engines:

3. Engines
==========

.. _sec-opening:

3.1 Opening an engine
---------------------

Mode ``e?`` of ``open()`` creates an engine. It is the short form of
mode ``e`` with the attribute ``op=rand``
:cite:`AlGharaibeh:UTR27`. The target names the source, and further
arguments are ``name=value`` attributes:

.. code-block:: unicon

   open(source, "e?", "provider=...", "seed=...")
   open(drbg, "e?", r, "seed" | "reseed", "entropy=...")

.. list-table:: Attributes of open() for an engine
   :header-rows: 1

   * - Attribute
     - Meaning
   * - ``provider=``
     - Where the source name is looked up
       (:ref:`section 3.3 <sec-providers>`)
   * - ``seed=``
     - A seed for a seedable engine, read the same way as a string
       seed (:ref:`section 5.1 <sec-seedforms>`)
   * - ``cipher=``, ``alg=``
     - The cipher or digest of an OpenSSL generator that takes one,
       such as ``ctr-drbg`` (cipher) or ``hash-drbg`` and
       ``hmac-drbg`` (digest) :cite:`AlGharaibeh:UTR27`. Every other
       source refuses them, and no engine takes ``iv=``, ``sig=`` or
       ``key=``
   * - An engine ``r``, then ``"seed"`` or ``"reseed"``
     - The entropy source of a DRBG and its role
       (:ref:`section 5.4 <sec-entropy>`)
   * - ``entropy=``, ``reseed=``
     - Entropy per byte from the source, and entropy bytes, for a
       DRBG or ``default`` (:ref:`section 5.4 <sec-entropy>`)

Attribute names are written in lower case. A handle owns its state,
so a program can hold several engines at once, including several with
the same source. ``open()`` fails if the source is unknown or is not
available on this machine:

.. code-block:: unicon

   procedure main()
      local r, key, name
      r := open("default", "e?") | stop(&errortext)
      key := reads(r, 32)
      write(*key, " bytes from ", r["source"])
      close(r)
      every name := "os" | "ctr-drbg" | "splitmix64" | "mt19937" do
         if r := open(name, "e?") then {
            write(name, ": source=", r["source"], " provider=", r["provider"])
            close(r)
            }
         else write(name, ": ", &errortext)
   end

prints:

::

   32 bytes from default
   os: source=os provider=unicon
   ctr-drbg: source=CTR-DRBG provider=openssl
   splitmix64: source=splitmix64 provider=unicon
   mt19937: unknown cryptographic algorithm or cipher

Engines are cryptographic handles, and cryptographic handles exist only
in builds with OpenSSL :cite:`OpenSSL`
(:ref:`section 12.2 <sec-noopenssl>`).

.. _sec-sources:

3.2 Sources
-----------

.. list-table:: Sources
   :header-rows: 1

   * - Target
     - Source
     - Secure
     - Seedable
   * - ``default``
     - OpenSSL's shared generator (``RAND_bytes``)
     - yes
     - no
   * - ``os``
     - The operating system's generator, read directly
     - yes
     - no
   * - ``cpu``, ``cpuseed``
     - The processor's random number instruction, with no further
       processing by Unicon
     - yes
     - no
   * - ``rdrand``, ``rdseed``, ``rndr``, ``rndrrs``
     - The named instruction, on the architecture that has it
     - yes
     - no
   * - ``ctr-drbg``, ``hash-drbg``, ``hmac-drbg``, ``seed-src`` and
       any other OpenSSL ``EVP_RAND`` name
     - A private OpenSSL generator for this handle; requires
       OpenSSL 3 or later
     - yes
     - no
   * - ``splitmix64``
     - SplitMix64 :cite:`Steele:SplitMix`; 64-bit builds only
     - no
     - yes
   * - ``rabbit``
     - The Rabbit stream cipher :cite:`RFC4503`
     - algorithm
     - yes
   * - A name with ``provider=custom``
     - C functions in the program
       (:ref:`section 8 <sec-custom>`)
     - as written
     - yes

The names in the first seven rows are case-insensitive.

``cpu`` uses RDRAND on x86-64 and RNDR on 64-bit ARM; ``cpuseed``
uses the instruction intended for seeding, RDSEED or RNDRRS. On a
``cpu`` or ``cpuseed`` handle, ``r["source"]`` reports the
instruction in use, such as ``"rdrand"``. The instruction names are
accepted only on their own architecture. A CPU source fails to open
with error 1311 when the processor lacks the instruction. On x86-64
the instructions are detected on every operating system, Intel Macs
included. On 64-bit ARM they are detected on Linux, FreeBSD and
macOS; Apple silicon reports them through
``hw.optional.arm.FEAT_RNG``, and a processor or macOS release
without the feature has no ``cpu`` source.

The secure engines are seeded by the operating system or by OpenSSL.
They are the engines to install when the results of ``?x`` must be
unpredictable: passwords, tokens, shuffles that an observer must not
reconstruct. ``default`` is the usual choice.

``splitmix64`` is the engine for repeatable sequences. Its state is
one 64-bit integer and its period is ``2^64``. It passes the BigCrush
test battery :cite:`LEcuyer:TestU01`, every 64-bit value is a valid
seed, and a draw costs a few arithmetic operations. It is not secure.
Opened without ``seed=``, it starts from a seed supplied by the
operating system, so two unseeded handles produce different
sequences.

``rabbit`` is the engine for repeatable sequences that must stay
unpredictable to anyone who does not know the seed. Its output is the
keystream of the Rabbit stream cipher :cite:`RFC4503`, under a 128-bit
key and a 64-bit IV, byte for byte; Rabbit is part of the eSTREAM
software portfolio. The algorithm is cryptographically secure, so the
output is as unpredictable as the seed is secret, and the Secure
column above reads "algorithm": a seed chosen by the program makes
``rabbit`` a seedable engine rather than a secure one. Opened without
``seed=``, it takes its key and IV from the operating system, and
``open()`` fails with ``&errornumber`` 1318 when the operating system
supplies none. It runs on 32-bit and 64-bit builds, and its keystream
does not depend on the word size.

.. _sec-providers:

3.3 Providers
-------------

Without ``provider=``, a target is looked up among Unicon's own
sources first (``default``, ``os``, the CPU sources, ``splitmix64``,
``rabbit``) and then among OpenSSL's ``EVP_RAND`` names, preferring OpenSSL's
default provider.
``provider=`` restricts the lookup:

.. list-table:: Values of provider=
   :header-rows: 1

   * - Value
     - The target is
   * - ``unicon``
     - One of Unicon's own sources
   * - ``openssl``
     - An ``EVP_RAND`` name from any loaded OpenSSL provider
   * - ``custom``
     - An engine written in C and bound through the foreign function
       interface :cite:`AlGharaibeh:UTR31`
       (:ref:`section 8 <sec-custom>`)
   * - Any other name
     - An ``EVP_RAND`` name from that OpenSSL provider, such as
       ``default``, ``fips`` or ``tpm2``

A provider name starts with a letter and holds only letters, digits,
``-``, ``_`` and ``.``; case does not matter. A provider that the
OpenSSL configuration does not activate is loaded on first use, from
OpenSSL's module directory, and stays loaded until the program ends.
It is loaded for random engines only: hashing, encryption and TLS in
the rest of the program do not use it.

``r["provider"]`` reports where an engine came from: ``unicon``,
``openssl``, ``custom``, or the name of the OpenSSL provider.

A TPM 2.0 is reached through the ``tpm2`` provider of the
tpm2-openssl project :cite:`TPM2:OpenSSL`. The provider registers its
generator as ``CTR-DRBG`` for compatibility; the bytes come from the
TPM.

.. code-block:: unicon

   r := open("ctr-drbg", "e?", "provider=tpm2") | stop(&errortext)

Each read is a command sent to the TPM, so the engine is slow. It
suits seeding another engine rather than drawing many numbers.

.. _sec-handle:

3.4 Operations on the handle
----------------------------

An engine supports the following operations, whether or not it is
installed (assigned to ``&random``).

.. list-table:: Operations on an engine r
   :header-rows: 1

   * - Operation
     - Result
   * - ``reads(r, n)``
     - A string of ``n`` random bytes. ``n`` must be positive:
       ``reads(r, 0)`` and ``reads(r, -1)`` are run-time error 205
   * - ``read(r)``
     - A string of 32 random bytes
   * - ``seek(r, n)``
     - Moves the engine ``n`` bytes forward, and ``seek(r, -n)``
       moves it ``n`` bytes back. Produces ``r``. Fails on a source
       that cannot move back (:ref:`section 6.4 <sec-seek>`)
   * - ``r["source"]``
     - The source. For an OpenSSL generator it is OpenSSL's spelling
       of the name, such as ``CTR-DRBG``; for an engine written in C
       it is the target as given
   * - ``r["provider"]``
     - The provider (:ref:`section 3.3 <sec-providers>`)
   * - ``r["state"]``
     - The state, an integer, for ``splitmix64`` and for an engine
       written in C that reports one
       (:ref:`section 8.3 <sec-customstate>`). Fails for every other
       source
   * - ``r["engine"]``
     - ``r`` itself (:ref:`section 4.1 <sec-randomfields>`)
   * - ``r["op"]``
     - ``"rand"``, the operation of every engine
   * - ``r["entropy"]``
     - The ``entropy=`` of a DRBG or ``default``, a real
       (:ref:`section 5.4 <sec-entropy>`)
   * - ``Attrib(r, "seed=" || s)``
     - Seeds the engine with ``s`` and produces ``s``. Fails on an
       engine that does not take the seed
   * - ``Attrib(r, "entropy=" || x, "reseed=" || b)``
     - Adds the bytes ``b``, each carrying ``x`` of a byte's worth of
       entropy, to a DRBG or ``default``
       (:ref:`section 5.4 <sec-entropy>`)
   * - ``close(r)``
     - Closes the engine

Once ``r`` is closed, ``r[s]`` is run-time error 174 for every name,
as it is for any closed file.

``Attrib()`` and ``open()`` read the value of ``seed=`` the same way
as a string seed (:ref:`section 5.1 <sec-seedforms>`). ``seed=``,
``entropy=`` and ``reseed=`` are the attributes that ``Attrib()`` sets
on an engine; the others are fixed by ``open()``. ``Attrib()`` applies
its settings in order, and a refused setting leaves the earlier ones
in effect.

On ``splitmix64`` and on engines written in C, the bytes of
``reads()`` are the engine's words, least significant byte first.
Each call consumes whole words, so ``reads(r, 3)`` advances the
engine by one word and discards the rest of it. An engine written in
C may instead produce the bytes itself
(:ref:`section 8.5 <sec-customdraws>`). On ``rabbit`` the bytes of
``reads()`` are the keystream itself, and ``reads(r, 3)`` consumes
three bytes of it.

.. code-block:: unicon

   procedure main()
      local r, s, os
      r := open("splitmix64", "e?", "seed=2026") | stop(&errortext)
      write(r["source"], " ", r["state"])
      s := r["state"]
      write(image(reads(r, 4)), " ", r["state"])
      write(image(Attrib(r, "seed=" || s)))          # rewind
      write(image(reads(r, 4)))
      os := open("os", "e?")
      write(image(os["state"]) | "os: no state")
      Attrib(os, "seed=1") | write("os: ", &errortext)
      open("os", "e?", "seed=1") | write("os: ", &errortext)
   end

prints:

::

   splitmix64 2026
   "#\x8d\x94\x91" -7046029254386351105
   "2026"
   "#\x8d\x94\x91"
   os: no state
   os: random source cannot be seeded
   os: random source cannot be seeded

``read()``, ``reads()``, ``seek()`` and ``seed=`` act on the same
state that ``?x`` uses when the engine is installed. A failed operation sets
``&errornumber`` and ``&errortext``; :ref:`section 10 <sec-errors>`
lists the codes.

.. _sec-selecting:

4. Selecting an Engine
======================

``&random := r`` installs the engine ``r``. From then on, every form
of ``?x`` in the current thread draws from ``r``. If another engine
was installed, ``r`` replaces it, and the replaced engine keeps its
state in its handle.

``&random := &null`` removes the installed engine. The built-in
generator then resumes with the state it had when the first engine
was installed: that state is set aside while engines are in use, and
draws from engines do not disturb it. With no engine installed,
``&random := &null`` has no effect.

.. code-block:: unicon

   procedure main()
      local r
      r := open("os", "e?") | stop(&errortext)
      &random := 5
      &random := r             # the built-in generator is set aside at 5
      every 1 to 10 do ?100    # draws from r
      &random := &null
      write(&random)
   end

prints:

::

   5

The following rules complete the definition.

* ``r`` must be an open engine. Any other file, or a closed engine,
  is run-time error 1316.
* The result of the expression ``&random := r`` is the variable
  ``&random``, whose value is an integer
  (:ref:`section 6.1 <sec-value>`), not ``r``.
* The installed engine is referenced by ``&random``. The program need
  not keep the handle in a variable of its own, and the handle is not
  reclaimed while it is installed. ``&random["engine"]`` produces it
  (:ref:`section 4.1 <sec-randomfields>`).
* Garbage collection never closes an engine. An engine that is
  replaced or removed while no variable holds it can no longer be
  closed, so an engine written in C never receives its
  ``NAME_close`` call (:ref:`section 8.3 <sec-customstate>`) and
  keeps what it holds until the program ends. A program that installs
  a handle straight from ``open()`` closes it with
  ``close(&random["engine"])`` before replacing it.
* Installing an engine affects the current thread and the threads it
  creates afterwards (:ref:`section 9 <sec-threads>`).
* If the installed engine is closed, the next ``?x`` is run-time
  error 1316.

.. _sec-randomfields:

4.1 Fields of ``&random``
-------------------------

``&random[s]`` reads a field of the installed engine. It is the same
as ``r[s]`` on the installed handle ``r``, with one addition:
``&random["engine"]`` is the handle itself.

.. list-table:: Fields of &random
   :header-rows: 1

   * - Expression
     - Result
   * - ``&random["engine"]``
     - The installed engine
   * - ``&random["source"]``, ``&random["provider"]``,
       ``&random["state"]``, ``&random["entropy"]``, ``&random["op"]``
     - The field of the installed engine (:ref:`section 3.4
       <sec-handle>`). Fails where the engine has no such value
   * - ``&random[i]``, for an integer ``i``
     - The ``i``-th character of the value of ``&random``, as for any
       other integer

Every field fails when no engine is installed. The fields are read
only: assigning to ``&random[s]`` is run-time error 111. A name that
no engine has is run-time error 1302. After the installed engine has
been closed, ``&random["engine"]`` still produces it, so that a
program can find it and replace it, and every other field is
run-time error 1316. Field names are not case sensitive.

.. code-block:: unicon

   procedure main()
      local r
      &random := open("splitmix64", "e?", "seed=7") | stop(&errortext)
      write(&random["source"], " ", &random["state"])
      ?10
      write(&random["state"] = &random)
      r := &random["engine"]
      &random := &null
      close(r)
      write(image(&random["engine"]) | "no engine")
   end

prints:

::

   splitmix64 7
   -7046029254386353124
   no engine

.. _sec-seeding:

5. Seeding
==========

Assigning an integer or a string to ``&random`` seeds the generator
in use.

.. list-table:: Seeding through &random
   :header-rows: 1

   * - Assignment
     - No engine installed
     - Seedable engine installed
     - Secure engine installed
   * - ``&random := 42``
     - Seeds the built-in generator with 42
     - Seeds the engine with 42
     - Error 1319
   * - ``&random := "42"``
     - Seeds the built-in generator with 42
     - Seeds the engine with 42
     - Error 1319
   * - ``&random := "a key"``
     - Error 101
     - Seeds the engine with the bytes of the string
     - Error 1319

.. _sec-seedforms:

5.1 Seed values
---------------

With an engine installed, a seed is interpreted as follows.

1. An integer is the seed.
2. A string that converts to an integer is that integer, however the
   number is written. ``&random := "42"`` and ``&random := 42``
   therefore give the same sequence, as they do for the built-in
   generator. ``" 42"``, ``"42.0"`` and ``"16r2A"`` are also 42, and
   ``"3.7"`` is 3.
3. Any other string seeds the engine with its bytes. This includes a
   string of digits too long for a word, and a key such as
   ``"9f86d081884c7d65"``. A key that must be used as bytes should
   not read as a number. ``rabbit`` reads its hexadecimal keys before
   this rule and rule 2 (:ref:`section 5.2 <sec-seedsplitmix>`).
4. A value of another type is converted to an integer as for the
   built-in generator. A real is truncated. A value that does not
   convert, including a large integer, is run-time error 101.

.. code-block:: unicon

   procedure main()
      local s
      &random := open("splitmix64", "e?") | stop(&errortext)
      every s := 42 | "42" | " 42" | "42.0" | "16r2A" | 3.7 | "a key" |
                 "9f86d081884c7d65" do {
         &random := s
         write(left(image(s), 20), &random)
         }
   end

prints each seed and the state of ``splitmix64`` that results:

::

   42                  42
   "42"                42
   " 42"               42
   "42.0"              42
   "16r2A"             42
   3.7                 3
   "a key"             -5064743501590428671
   "9f86d081884c7d65"  -3052329501272645711

``seed=`` in ``open()`` and ``Attrib()`` supplies a string, read by
rules 2 and 3.

.. _sec-seedsplitmix:

5.2 Seeding ``splitmix64`` and ``rabbit``
-----------------------------------------

An integer seed becomes the state of ``splitmix64``. Seed 0 produces
the published SplitMix64 sequence, whose first word is
``16rE220A8397B1DCDAF``.

A string seed is folded into the state eight bytes at a time, least
significant byte first, with the last group padded with zeros. Each
group is mixed with SplitMix64's output function, and the length of
the string is mixed in last, so ``"a"`` and ``"a\0"`` give different
states. The same string always gives the same state.

``rabbit`` takes a key and an IV from a seed and starts its keystream
from the beginning:

* A string of 48 hexadecimal digits is a key of 32 digits followed by
  an IV of 16, each in memory order: the first two digits are the
  first byte.
* A string of 16 hexadecimal digits is a new IV under the current
  key. It is read as hexadecimal even when it consists of decimal
  digits only.
* An integer, or a string that converts to one, gives its eight bytes,
  least significant first, twice as the key and once as the IV. A
  negative integer is taken in two's complement.
* Any other string gives the first 24 bytes of its SHA-256 digest as
  the key and the IV.

.. code-block:: unicon

   procedure main()
      local r, s
      r := open("rabbit", "e?") | stop(&errortext)
      &random := r
      &random := "000102030405060708090a0b0c0d0e0f1011121314151617"
      s := reads(r, 8)
      &random := "1011121314151617"         # the same IV again
      write(if reads(r, 8) == s then "keystream restarted")
      &random := "correct horse battery staple"
      s := reads(r, 8)
      &random := "correct horse battery staple"
      write(if reads(r, 8) == s then "same passphrase, same keystream")
   end

prints:

::

   keystream restarted
   same passphrase, same keystream

Engines written in C receive seeds through their own functions
(:ref:`section 8.4 <sec-customseed>`).

.. _sec-unseedable:

5.3 Engines that cannot be seeded
---------------------------------

Assigning a seed to ``&random`` while a secure engine is installed is
run-time error 1319, *random source cannot be seeded*, with the engine
as the offending value. The same error results when an engine written
in C refuses a seed or has no seed function.

This is an error and not a failure because a seed is nearly always a
statement of its own: a failure would go unnoticed, and a program
that expects a repeatable sequence would silently not get one. As
with any run-time error, ``&error`` converts it to failure:

.. code-block:: unicon

   procedure main()
      &random := open("os", "e?") | stop(&errortext)
      &error := 1
      if not (&random := 42) then
         write("not seeded: ", &errortext)
   end

prints:

::

   not seeded: random source cannot be seeded

Seeding through the handle follows the convention of ``open()`` and
``Attrib()`` instead: with ``seed=`` both fail on such an engine, set
``&errornumber`` to 1319 and leave the engine as it was
(:ref:`section 3.4 <sec-handle>`).

.. _sec-entropy:

5.4 Entropy for a DRBG
----------------------

A DRBG (``ctr-drbg``, ``hash-drbg``, ``hmac-drbg``) takes its
entropy from the operating system when it is opened, and again each
time it reseeds, on the schedule OpenSSL sets for it: after a number
of requests and after a time interval. A program can give it entropy
of its own in two ways: an engine as its source, read at each of
these points, and bytes supplied with ``reseed=``.

**A source engine.** Any engine may be passed to ``open()`` as the
source of a DRBG. A word after it gives its role:

.. list-table:: Roles of a source engine
   :header-rows: 1

   * - Word
     - Role
   * - ``"reseed"``, or no word
     - The source's bytes are added to the operating system's
       entropy.
   * - ``"seed"``
     - The source is the only entropy. The DRBG's output depends on
       the source alone, so a repeatable source, such as a seeded
       ``splitmix64``, gives a repeatable DRBG.

**entropy=** states how much entropy each byte from the source or
from ``reseed=`` carries, as a fraction of a byte's worth: a real
greater than 0 and at most 1, 1 by default. The DRBG reads enough
bytes for its full strength. A 256-bit DRBG reads 32 bytes at
``entropy=1`` and 64 bytes at ``entropy=0.5``, and in the ``"seed"``
role it also reads a nonce of half that much when it is opened;
``r["entropy"]`` reports the value. If the source fails, every read
from the DRBG fails until a reseed from the source succeeds.

A source engine stays with its DRBG until the DRBG is closed, even
after the program closes the source engine. Garbage collection does
not close engines (:ref:`section 4 <sec-selecting>`), so a program
should keep its source engines in variables and close them after
their DRBGs.

**reseed=** supplies entropy bytes directly, through ``open()`` or
``Attrib()``, and produces them. A DRBG needs enough bytes for its
full strength at the current ``entropy=``, and fails with error 1319
otherwise. On ``default``, OpenSSL's shared generator, any number of
bytes is added, credited with ``entropy=`` of their length. Other
sources fail with error 1319.

.. code-block:: unicon

   procedure main()
      local s, d, d2, k, k2, b
      s := open("cpuseed", "e?") | open("os", "e?")
      d := open("ctr-drbg", "e?", s, "entropy=0.5") | stop(&errortext)
      write(d["entropy"], " ", *reads(d, 16))

      k := open("splitmix64", "e?", "seed=7")
      k2 := open("splitmix64", "e?", "seed=7")
      d := open("ctr-drbg", "e?", k, "seed")
      d2 := open("ctr-drbg", "e?", k2, "seed")
      b := reads(d, 8)
      write(if b == reads(d2, 8) then "repeatable" else "different")
      every close(d | d2 | k | k2)

      d := open("ctr-drbg", "e?")
      Attrib(d, "reseed=" || reads(s, 32)) & write("reseeded")
      Attrib(d, "entropy=0.5", "reseed=" || reads(s, 32)) |
         write(&errortext)
   end

prints:

::

   0.5 16
   repeatable
   reseeded
   random source cannot be seeded

A DRBG cannot be seeded with ``seed=`` or ``&random := n``
(:ref:`section 5.3 <sec-unseedable>`); a repeatable DRBG takes a
source engine in the ``"seed"`` role.

Under OpenSSL's FIPS provider (``provider=fips``), OpenSSL uses bytes
that a program supplies as additional input rather than entropy, as
NIST SP 800-90A :cite:`NIST:SP800-90A` requires.

.. _sec-reading:

6. State
========

.. _sec-value:

6.1 The value of ``&random``
----------------------------

``&random`` is always an integer.

.. list-table:: The value of &random
   :header-rows: 1

   * - Generator in use
     - Value
   * - Built-in generator
     - Its state
   * - ``splitmix64``
     - The engine's state, updated by every draw. The state is a
       signed 64-bit integer, so it is negative about half the time
   * - An engine written in C that reports its state
       (:ref:`section 8.3 <sec-customstate>`)
     - The engine's state, updated by every draw
   * - Any other engine
     - The state of the built-in generator that was set aside. It
       does not change as the engine draws

With ``splitmix64`` or an engine that reports its state installed,
``&random`` also follows ``reads()``, ``read()``, ``seek()`` and
``seed=`` on the handle, and equals ``r["state"]``.
The exception is a handle shared between threads
(:ref:`section 9 <sec-threads>`).

6.2 Saving and restoring
------------------------

With the built-in generator, ``splitmix64``, or an engine written in
C that reports its state and seeds from it in use, saving ``&random``
and assigning it back resumes the sequence exactly:

.. code-block:: unicon

   procedure main()
      local saved, x
      &random := open("splitmix64", "e?", "seed=2026") | stop(&errortext)
      saved := &random
      x := ?1000
      &random := saved
      write(x, " ", ?1000)
   end

prints:

::

   52 52

The same is done through the handle with ``r["state"]`` and
``Attrib(r, "seed=" || state)``, whether or not ``r`` is installed
(:ref:`section 3.4 <sec-handle>`).

The other engines have no state that ``&random`` reports. Reading
``&random`` succeeds, but assigning the value back is a seed: it
raises error 1319 on a secure engine, and it seeds an engine written
in C with that integer, which does not resume its sequence.

.. _sec-reversible:

6.3 Reversible assignment and swaps
-----------------------------------

Reversible assignment undoes what it changed. When ``&random <- x``
or ``&random <-> y`` is resumed, the engine that was installed
before, the state of the built-in generator and the value of
``&random`` are all restored. This confines an engine to one
expression:

.. code-block:: unicon

   procedure main()
      local sec, words, pw
      sec := open("os", "e?") | stop(&errortext)
      words := ["amber", "birch", "cedar", "delta", "ember", "flint"]
      &random := 7
      (&random <- sec) & (pw := ?words) & &fail
      write(&random)           # 7: the built-in generator is back
   end

prints:

::

   7

If the same ``splitmix64`` engine, or the same engine written in C
that reports its state, is installed before and after, as in
``&random <- 99``, its earlier state is restored, as the built-in
generator's is, even if other threads drew from it in the meantime.
On an engine written in C the state is restored by seeding the
engine with it. Draws taken from any other engine are not returned
to it, and a seed given to it stays in effect.

A swap, ``:=:`` or ``<->``, that would raise error 1319 raises it
before either operand changes. A swap that meets a closed engine or a
value of the wrong type raises the error of the corresponding
assignment; if ``&random`` is the right operand, the left operand has
been assigned by then.

.. _sec-seek:

6.4 Moving through the stream
-----------------------------

``seek(r, n)`` moves an engine through its output without producing
it: ``seek(r, n)`` moves ``n`` bytes forward, and ``seek(r, -n)``
moves ``n`` bytes back. It produces ``r``, and ``seek(r, 0)`` leaves
the engine as it is. On the built-in sources,
``seek(r, n)`` leaves the engine where ``reads(r, n)`` would have,
and on ``splitmix64`` the next ``reads(r, n)`` after ``seek(r, -n)``
repeats the last ``n`` bytes read. A DRBG's output depends on the
sizes of the reads as well as their total, so on a DRBG
``seek(r, n)`` matches one ``reads(r, n)``, not several smaller reads
that add up to ``n``.

How an engine moves depends on its source.

* ``splitmix64`` moves by whole words in either direction, so a
  count that is not a multiple of 8 moves to the next word boundary
  beyond it. Every move, however long, is one addition to the
  state.
* ``rabbit`` moves by bytes in either direction, back as far as the
  start of the keystream; a move further back fails with
  ``&errornumber`` 1328. Rabbit computes its keystream in blocks of
  16 bytes, one step of the cipher for each block passed over, and a
  move back computes the keystream again from its start.
* An engine written in C with ``NAME_skip`` moves itself
  (:ref:`section 8.5 <sec-customdraws>`).
* Every other source moves forward by drawing the bytes and
  discarding them, and cannot move back: ``seek(r, n)`` with
  ``n < 0`` fails with ``&errornumber`` 1328.

.. code-block:: unicon

   procedure main()
      local r, s, os
      r := open("splitmix64", "e?", "seed=2026") | stop(&errortext)
      s := reads(r, 24)
      seek(r, -16)                          # back two words
      write(if reads(r, 8) == s[9:17] then "second word again")
      seek(r, 8000000)                      # a million words ahead
      write(r["state"])
      os := open("os", "e?")
      seek(os, -8) | write("os: ", &errortext)
   end

prints:

::

   second word again
   4147157754398404436
   os: random source cannot move back

.. _sec-draws:

7. How ``?x`` Draws
===================

Every form of ``?x`` reduces to one of two draws: a real ``u`` in
``[0,1)``, or an index in ``0..n-1``. The generator in use decides
how each is made.

.. list-table:: Draws
   :header-rows: 1

   * - Generator in use
     - Real ``u``
     - Index in ``0..n-1``
   * - Built-in generator
     - The next state, scaled into ``[0,1)``
     - ``u * n``, truncated
   * - Engine
     - The top 53 bits of a word, divided by ``2^53``
     - A word modulo ``n``, after rejecting the lowest
       ``2^w mod n`` words
   * - Engine written in C that supplies reals
       (:ref:`section 8.5 <sec-customdraws>`)
     - The engine's real
     - ``u * n``, truncated

.. list-table:: Results of ?x
   :header-rows: 1

   * - Expression
     - Result
   * - ``?0``
     - ``u``
   * - ``?n``, ``n > 0``
     - An index plus 1
   * - ``?x`` for a string, cset, list, set, table or record of size
       ``n``
     - The element or variable at an index; fails if ``n`` is 0
   * - ``?n``, ``n`` a large integer
     - Digits built from successive reals

For a set or table, the index counts elements in the order that
``!x`` generates them. That order is not specified, but it is the
same each time a program builds the same structure in the same way,
so a seeded generator gives the same results on every run.

The mapping of the built-in generator is fixed: a program that seeds
it gets the same results in every release of Unicon. With an engine,
rejection makes every value of ``?n`` equally likely for any ``n``
that fits a word. On a 32-bit build a real takes 27 and 26 bits of
two words. Large-integer ``?n`` is not exactly uniform under any
generator.

``splitmix64`` computes each word directly, and ``rabbit`` one block
of 16 bytes for every two words. The secure engines
supply each word from their byte stream with one call to the source,
so ``?x`` on them is far slower. They are for programs that need
unpredictable draws, not fast ones. The following times are one
measurement in the interpreter on x86-64 Linux.

.. list-table:: Seconds for twenty million ?100
   :header-rows: 1

   * - Generator in use
     - Seconds
   * - Built-in generator
     - 0.6
   * - ``splitmix64``
     - 0.8
   * - ``rabbit``
     - 1.2
   * - ``os``
     - 5.5
   * - ``ctr-drbg``
     - 9.1
   * - ``default``
     - 13.9

With no engine installed, engines cost ``?x`` one test per draw.

.. _sec-custom:

8. Engines Written in C
=======================

With ``provider=custom``, the target of ``open()`` names an engine
that the program itself supplies as C functions: in ``$C`` blocks of
its source, or in ``.c`` and ``.h`` files named by ``$include``
:cite:`AlGharaibeh:UTR31`. Nothing is built or installed separately.
The resulting handle is an engine like any other: it serves
``reads()``, it can be installed in ``&random``, and it can be seeded.

Engines written in C require a build with both OpenSSL and the
foreign function interface.

8.1 A complete engine
---------------------

The following program supplies and uses ``xorshift64*``
:cite:`Vigna:xorshift`, a generator with 64 bits of state:

.. code-block:: unicon

   procedure main()
      &random := open("xs", "e?", "provider=custom", "seed=1") |
         stop(&errortext)
      every 1 to 10 do writes(?6, " ")
      write()
   end

   $C
   #include <stdint.h>
   #include <stddef.h>

   size_t xs_size(void) { return sizeof(uint64_t); }
   void xs_seed(uint64_t *s, uint64_t v) { *s = v ? v : 1; }
   uint64_t xs_next(uint64_t *s)
   {
      uint64_t x = *s;
      x ^= x >> 12; x ^= x << 25; x ^= x >> 27;
      *s = x;
      return x * 0x2545F4914F6CDD1DULL;
   }
   $Cend

prints:

::

   2 6 2 4 3 2 4 2 3 6

The engine named ``xs`` is the three functions ``xs_size``,
``xs_seed`` and ``xs_next``. ``open()`` finds them by name, and the
runtime calls them directly.

.. _sec-customfuncs:

8.2 Engine functions
--------------------

An engine named ``NAME`` is a set of C functions whose names begin
with ``NAME_``.

.. list-table:: Functions of an engine named NAME
   :header-rows: 1

   * - Function
     - Required
     - Purpose
   * - ``size_t NAME_size(void)``
     - yes
     - The size of the engine's state in bytes, from 1 to ``2^30``
   * - ``uint64_t NAME_next(void *s)``
     - this or ``NAME_next32``
     - The next 64 random bits
   * - ``uint32_t NAME_next32(void *s)``
     - this or ``NAME_next``
     - The next 32 random bits. Used when there is no ``NAME_next``
   * - ``void NAME_seed(void *s, uint64_t v)``
     - no
     - Seeds the engine with an integer
   * - ``void NAME_seedbytes(void *s, const char *b, size_t n)``
     - no
     - Seeds the engine with the ``n`` bytes at ``b``
   * - ``double NAME_real(void *s)``
     - no
     - The next real in ``[0,1)``
   * - ``void NAME_bytes(void *s, char *b, size_t n)``
     - no
     - Stores the next ``n`` random bytes at ``b``, for ``reads()``
       and ``read()``
   * - ``int NAME_skip(void *s, int64_t n)``
     - no
     - Moves the engine ``n`` bytes forward, or ``-n`` bytes back, for
       ``seek()``. Returns 0, or another value to refuse the move
   * - ``int NAME_open(void *s)``
     - no
     - Prepares a new handle's state. Returns 0, or another value to
       make ``open()`` fail
   * - ``void NAME_close(void *s)``
     - no
     - Releases what ``NAME_open`` acquired, when the handle is closed
   * - ``int64_t NAME_state(void *s)``
     - no
     - The whole state of the engine as one integer, for
       ``r["state"]`` and ``&random``

The prototypes may vary as follows.

* The state parameter ``s`` may be declared as any pointer type, such
  as ``uint64_t *`` or a pointer to a struct.
* ``NAME_seed`` may take a ``uint32_t``, and then receives the low 32
  bits of the seed.
* ``NAME_seed`` and ``NAME_seedbytes`` may return ``int``. A result
  other than 0 refuses the seed
  (:ref:`section 5.3 <sec-unseedable>`).
* ``NAME_seedbytes`` may omit ``n`` and take a NUL-terminated string.
  A Unicon seed string that contains a NUL byte cannot be passed to
  such a function, and is refused.
* ``NAME_bytes`` may return ``int``. A result other than 0 makes the
  read fail with ``&errornumber`` 1318.
* ``NAME_skip`` may return ``void`` if it accepts every move.
* ``NAME_close`` may return ``int``; the result is ignored.
* ``NAME_state`` may return ``uint64_t``, ``int32_t`` or
  ``uint32_t``. A ``uint64_t`` result is reported as the signed
  64-bit integer with the same bits.

.. _sec-customstate:

8.3 State
---------

Each handle has its own state: ``NAME_size()`` bytes, filled with
zeros, that ``open()`` allocates and passes to every other function
as ``s``. Only the engine's functions read or write it. The state is
cleared and freed when the handle is closed.

Two handles opened on the same engine name are independent
generators.

An engine whose whole state is one integer reports it with
``NAME_state``. ``r["state"]`` then produces it, and while the engine
is installed ``&random`` follows it as it does for ``splitmix64``
(:ref:`section 6.1 <sec-value>`). When ``NAME_seed`` sets the state
to the seed it is given, assigning the value of ``&random`` back
resumes the sequence. Reading the state of an engine that has not
been seeded seeds it first, as its first draw would
(:ref:`section 8.4 <sec-customseed>`). On a 32-bit build a state that
does not fit a 32-bit integer is not reported: ``r["state"]`` fails
and ``&random`` does not follow the engine. Without ``NAME_state``,
``r["state"]`` fails (:ref:`section 12.1 <sec-bigstate>`).

.. code-block:: unicon

   procedure main()
      local saved, x
      &random := open("ctr", "e?", "provider=custom", "seed=40") |
         stop(&errortext)
      saved := &random
      x := ?1000
      write(saved, " ", &random)
      &random := saved
      write(x = ?1000)
   end

   $C
   #include <stdint.h>
   #include <stddef.h>

   size_t ctr_size(void) { return sizeof(uint64_t); }
   void ctr_seed(uint64_t *s, uint64_t v) { *s = v; }
   uint64_t ctr_state(uint64_t *s) { return *s; }
   uint64_t ctr_next(uint64_t *s)
   {
      uint64_t z = (*s += 0x9E3779B97F4A7C15ULL);
      z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ULL;
      return z ^ (z >> 31);
   }
   $Cend

prints:

::

   40 -7046029254386353091
   626

An engine that holds an operating-system resource, such as an open
device, acquires it in ``NAME_open`` and releases it in
``NAME_close``. ``open()`` calls ``NAME_open`` once, after allocating
the state and before any other call on it. When ``NAME_open`` returns
a value other than 0, ``open()`` fails: if the function left
``errno`` set, ``&errno`` and ``&errortext`` report it as they do for
a failed system call; otherwise ``&errornumber`` is 1318 and
``&errortext`` names the function and its result. ``NAME_close`` is
called once, before the state is cleared, when a handle whose
``NAME_open`` succeeded, or that has no ``NAME_open``, is closed.

The following engine reads the hardware random number generator that
Linux provides as ``/dev/hwrng``. It has no seed function, so it takes
no seed (:ref:`section 8.4 <sec-customseed>`):

.. code-block:: unicon

   procedure main()
      &random := open("hwrng", "e?", "provider=custom") |
         stop(&errortext)
      every 1 to 10 do writes(?6, " ")
      write()
   end

   $C
   #include <fcntl.h>
   #include <stdint.h>
   #include <stddef.h>
   #include <unistd.h>

   struct hwrng { int fd; };

   static int hwrng_fill(struct hwrng *h, void *b, size_t n)
   {
      char *p = b;
      while (n > 0) {
         ssize_t k = read(h->fd, p, n);
         if (k <= 0) return -1;
         p += k;
         n -= (size_t)k;
         }
      return 0;
   }

   size_t hwrng_size(void) { return sizeof(struct hwrng); }

   int hwrng_open(struct hwrng *h)
   {
      h->fd = open("/dev/hwrng", O_RDONLY | O_CLOEXEC);
      return h->fd < 0 ? -1 : 0;
   }

   void hwrng_close(struct hwrng *h) { close(h->fd); }

   uint64_t hwrng_next(struct hwrng *h)
   {
      uint64_t w = 0;
      hwrng_fill(h, &w, sizeof(w));
      return w;
   }

   int hwrng_bytes(struct hwrng *h, char *b, size_t n)
   {
      return hwrng_fill(h, b, n);
   }
   $Cend

Where the device is missing or the program may not read it, ``open()``
fails with the system's message, such as ``Permission denied``.
``reads()`` reports a failed read of the device through
``hwrng_bytes``.

.. _sec-customseed:

8.4 Seeding
-----------

A seed, interpreted as in :ref:`section 5.1 <sec-seedforms>`, reaches
the engine according to the seed functions it has.

.. list-table:: Delivery of a seed to an engine written in C
   :header-rows: 1

   * - Seed
     - ``NAME_seed`` only
     - ``NAME_seedbytes`` only
     - Both
   * - Integer ``i``
     - ``NAME_seed(s, i)``
     - The decimal digits of ``i``, as bytes
     - ``NAME_seed(s, i)``
   * - String that converts to an integer ``i``
     - ``NAME_seed(s, i)``
     - The bytes of the string
     - ``NAME_seed(s, i)``
   * - Any other string
     - ``NAME_seed`` with the string folded to 64 bits as
       :ref:`section 5.2 <sec-seedsplitmix>` describes
     - The bytes of the string
     - The bytes of the string
   * - None before the first draw
     - 64 bits from the operating system
     - 32 bytes from the operating system
     - 64 bits from the operating system

An engine with only ``NAME_seedbytes`` therefore gets the same seed
from ``&random := 42`` and ``&random := "42"``. An engine that is
drawn from before the program has seeded it is seeded from the
operating system at that first draw. A ``NAME_seedbytes`` that takes
a NUL-terminated string receives those 32 bytes as 64 hexadecimal
digits. A negative integer reaches ``NAME_seed`` as its 64-bit two's
complement on every build: ``&random := -1`` passes all ones.

An engine with neither ``NAME_seed`` nor ``NAME_seedbytes`` takes no
seed. It is drawn from without being seeded, and a seed given to it is
refused as for a secure engine (:ref:`section 5.3 <sec-unseedable>`).

.. _sec-customdraws:

8.5 Words, bytes, reals and moves
---------------------------------

The runtime builds words from the engine's results so that the
engine's byte stream is the same on every build.

* On a 64-bit build with ``NAME_next32``, a word is two calls, the
  first giving its low half.
* On a 32-bit build with ``NAME_next``, each result supplies two
  words, the low half first.

``reads()`` delivers these words least significant byte first.

An engine with ``NAME_bytes`` produces the bytes of ``reads()`` and
``read()`` itself. Each read is a single call with the whole count,
so ``reads(r, n)`` is ``NAME_bytes(s, b, n)``, and the engine decides
how its output maps to bytes, for instance taking whole blocks of a
stream cipher's keystream. ``?x`` still draws words through
``NAME_next`` or ``NAME_next32``.

An engine with ``NAME_skip`` serves ``seek(r, n)`` with the single
call ``NAME_skip(s, n)``. The count is in bytes and negative for a
move back; the engine decides how a count maps to its own steps, for
instance whole blocks of a keystream, or a jump that does not compute
the values passed over. A result other than 0 refuses the move:
``seek()`` fails with ``&errornumber`` 1328 for a move back and 1318
for a move forward. Without ``NAME_skip``, ``seek()`` moves forward
by drawing and discarding words, or bytes from ``NAME_bytes`` in
calls of at most 65536 bytes, and cannot move back.

An engine without ``NAME_real`` serves ``?x`` from its words, as
every built-in engine does (:ref:`section 7 <sec-draws>`). An engine
with ``NAME_real`` serves ``?x`` from its reals alone: ``?0`` is the
engine's real, and ``?n`` and the structure forms scale one real by
``n``. ``reads()`` still delivers words. A real outside ``[0,1)`` is
run-time error 1318.

The following engine uses the optional forms. It is the 32-bit PCG
generator :cite:`ONeill:PCG`, with a state of two integers, a seed
function that takes bytes and refuses an empty seed, and reals of its
own:

.. code-block:: unicon

   procedure main()
      local r
      r := open("pcg", "e?", "provider=custom") | stop(&errortext)
      write(r["source"], " ", r["provider"])
      &random := r
      &random := "a pass phrase"
      every 1 to 5 do writes(?100, " ")
      write(?0)
      &error := 1
      (&random := "") | write(&errortext)
   end

   $C
   #include <stdint.h>
   #include <stddef.h>

   typedef struct { uint64_t state, inc; } pcg;

   size_t pcg_size(void) { return sizeof(pcg); }

   uint32_t pcg_next32(pcg *p)
   {
      uint64_t old = p->state;
      uint32_t x = (uint32_t)(((old >> 18) ^ old) >> 27), rot = old >> 59;
      p->state = old * 6364136223846793005ULL + p->inc;
      return (x >> rot) | (x << ((-rot) & 31));
   }

   /* FNV-1a of the seed bytes; an empty seed is refused */
   int pcg_seedbytes(pcg *p, const char *b, size_t n)
   {
      uint64_t h = 14695981039346656037ULL;
      size_t i;
      if (n == 0) return 1;
      for (i = 0; i < n; i++)
         h = (h ^ (unsigned char)b[i]) * 1099511628211ULL;
      p->state = 0; p->inc = (h << 1) | 1;
      pcg_next32(p); p->state += h; pcg_next32(p);
      return 0;
   }

   double pcg_real(pcg *p) { return pcg_next32(p) / 4294967296.0; }
   $Cend

prints:

::

   pcg custom
   99 17 73 8 48 0.9528309749439359
   random source cannot be seeded

Two larger engines are among the examples of the foreign function
interface (:cite:`AlGharaibeh:UTR31`, section 8.8): ``mtengine``, the
64-bit Mersenne Twister :cite:`Nishimura:MT64`, and ``rabbitengine``,
the Rabbit stream cipher :cite:`RFC4503`.

8.6 Names, lookup and errors
----------------------------

An engine name consists of letters, digits and underscores, does not
begin with a digit, and is case-sensitive. A target of the form
``pkg::NAME`` names an engine whose functions are declared in package
``pkg``.

``open()`` looks the functions up among the program's global
procedures, as ``proc()`` looks up a procedure by name. Only C
functions bound by a prototype qualify: a Unicon procedure, or a C
function in the ``loadfunc()`` calling convention
(:cite:`AlGharaibeh:UTR31`, section 7.3), with the name of an engine
function is not accepted in its place.

The functions may also come from a library built beforehand. A
``$C`` block that names the library and lists the prototypes binds
them:

.. code-block:: unicon

   $C
   "xs" { size_t xs_size(void), void xs_seed(uint64_t *s, uint64_t v),
          uint64_t xs_next(uint64_t *s) }
   $Cend

So does ``loadfunc()`` with a prototype, when its result is assigned
to a global variable with the function's name.

When a required function is missing, a prototype does not match, or
``NAME_size()`` is out of range, ``open()`` fails with
``&errornumber`` 1311 and an ``&errortext`` that names the function:

::

   unknown cryptographic algorithm or cipher: no C function mt_next
   unknown cryptographic algorithm or cipher: mt_next is not uint64_t mt_next(void *)

Every call into an engine written in C is made while holding one
lock, shared by all such engines. A handle that several threads use
therefore takes each step of the engine once, and an engine's
functions need no locking of their own
(:ref:`section 9 <sec-threads>`).

.. _sec-pr200:

8.7 Relation to PR #200
-----------------------

Don Ward's PR #200 :cite:`Ward:PR200` gives Unicon loadable random
number generator libraries, with libraries for Rabbit, RANLUX++ and
the GSL collection of generators. PR #200 showed what a choice of
generators behind ``?x`` gives Unicon programs, and that users can add
generators of their own without rebuilding Unicon. PR #200 defined a
compact library interface of six entry points for that purpose, and
the functions of an engine written in C follow its model:

.. list-table:: PR #200 entry points and engine functions
   :header-rows: 1

   * - PR #200 entry point
     - Engine function
   * - ``startRng``
     - ``NAME_size``, with the state allocated by ``open()``
   * - ``putSeed``
     - ``NAME_seed``, ``NAME_seedbytes``
   * - ``getRandomInt``
     - ``NAME_next``, ``NAME_next32``
   * - ``getRandomBits``
     - ``NAME_bytes``, and ``NAME_skip`` for a request without a
       buffer
   * - ``getRandomFpt``
     - ``NAME_real``
   * - ``getErrorText``
     - None; errors are reported through ``&errornumber`` and
       ``&errortext``

``rabbitengine`` is the Rabbit generator of PR #200's ``rngRbt``
library written as an engine. For the same seeds it produces the same
results from ``?x`` as that library.

The built-in ``rabbit`` engine produces the same keystream as
``rngRbt`` for the same 48-digit key and IV, and for the same integer
seed. Its ``?x`` results differ: ``rabbit`` draws words as every
built-in source does (:ref:`section 7 <sec-draws>`), while ``rngRbt``
scales a real for each draw and discards the bytes left in a block.
``rabbitengine`` is the engine for reproducing ``rngRbt``'s results.

PR #200's function ``rngbits(n)`` gives ``n`` bits of a generator's
output as a list of integers, and ``rngbits(-n)`` moves the generator
past ``n`` bits. On an engine with ``NAME_bytes`` and ``NAME_skip``,
``reads()`` and ``seek()`` make the same calls into the generator, so
``rngbits()`` can be written in Unicon with identical results. For
``rabbitengine`` each call is one call of the keystream function or
of the block skip, as in ``rngRbt``:

.. code-block:: unicon

   procedure rngbits(r, n)
      local s, L, i, k, w
      if n < 0 then return seek(r, (-n + 7) / 8)
      if n = 0 then n := 128                # one Rabbit block
      s := reads(r, (n + 7) / 8)
      L := []
      every i := 1 to *s by 8 do {
         w := 0
         every k := min(i + 7, *s) to i by -1 do w := w * 256 + ord(s[k])
         if w >= 2 ^ 63 then w -:= 2 ^ 64   # a signed 64-bit word
         put(L, w)
         }
      return L
   end

.. _sec-threads:

9. Threads and Co-expressions
=============================

The installed engine is a property of a thread, like ``&random``
itself.

**Inheritance.** A new thread, created with ``thread`` or
``spawn()``, starts with the engine its creator had installed at that
moment. A program that installs a secure engine therefore keeps it in
every thread it creates afterwards. The new thread's built-in
generator has a fresh seed of its own, which the thread uses if it
assigns ``&null``. A thread whose creator had no engine starts on the
built-in generator.

**Shared handles.** The creator and the new thread share one handle,
and so one state. Draws from a shared handle are safe, and their
interleaving between threads is unspecified. On ``splitmix64``,
``rabbit`` and engines written in C each draw takes its own step of
the engine, so
the threads together draw exactly the values that one thread would
draw from the same seed, in some order:

.. code-block:: unicon

   procedure main()
      local shared, solo, T, i
      &random := open("splitmix64", "e?", "seed=7") | stop(&errortext)
      shared := mutex([])
      T := []
      every 1 to 4 do
         put(T, thread every 1 to 1000 do put(shared, ?1000000))
      every wait(!T)

      &random := 7                        # the same 4000 draws, one thread
      solo := []
      every 1 to 4000 do put(solo, ?1000000)

      shared := sort(shared)
      solo := sort(solo)
      every i := 1 to 4000 do
         if shared[i] ~= solo[i] then stop("different")
      write("same ", *shared, " draws")
   end

prints:

::

   same 4000 draws

With a shared handle that reports its state, such as
``splitmix64``, ``&random`` in each thread is
the engine's state as of that thread's own last draw or seed;
``r["state"]`` is the state now.

A shared handle must stay open while other threads draw from it.
A source engine (:ref:`section 5.4 <sec-entropy>`) may serve DRBGs in
several threads at once.

**Separate streams.** A thread that needs a repeatable stream of its
own installs its own engine:

.. code-block:: unicon

   procedure main()
      local t, i, r
      r := open("splitmix64", "e?", "seed=1") | stop(&errortext)
      &random := r
      t := thread write("inherited: ", ?100)
      wait(t)
      &random := 1
      write("creator:   ", ?100)
      every i := 1 to 3 do {
         t := thread {
            &random := open("splitmix64", "e?", "seed=" || i)
            write("thread ", i, ": ", ?100, " ", ?100, " ", ?100)
            }
         wait(t)
         }
   end

prints:

::

   inherited: 66
   creator:   66
   thread 1: 66 20 91
   thread 2: 11 27 52
   thread 3: 54 62 30

**Co-expressions.** Co-expressions that run in one thread share its
engine, exactly as they share ``&random``.

**keyword().** ``keyword("random", ce)`` is the ``&random`` variable
of the thread of ``ce``. For the current thread, assigning to it is
the same as assigning to ``&random``. For another thread, a facility
for debugging and monitoring, only an integer can be assigned, and it
changes only the integer: it does not install, remove or seed an
engine there, and the next draw from an engine installed there that
reports its state replaces it.

**Signal handlers.** In the interpreter, a ``trap()`` handler for an
asynchronous signal runs between instructions, in whichever thread
reaches an instruction boundary first, so ``?x`` and ``&random := n``
in a handler act on that thread's engine. Programs compiled with
``iconc``, and concurrent builds without C11 atomics, run a handler
as soon as the signal arrives, which can be in the middle of a draw.
There a handler should draw only from the built-in generator or
``splitmix64``, because the other sources cannot be entered again
while a draw is under way.

.. _sec-errors:

10. Errors
==========

Operators, field references, and ``reads()`` given a count that is
not positive, raise run-time errors, which ``&error`` converts to
failure.

.. list-table:: Run-time errors of &random, ?x, reads() and fields
   :header-rows: 1

   * - Number
     - Raised when
     - Offending value
   * - 101
     - Assigning to ``&random`` a value that is not an engine,
       ``&null`` or a string and does not convert to an integer. With
       no engine installed, assigning a string that does not convert
       to an integer. In a build without OpenSSL, assigning any file
     - The value
   * - 111
     - Assigning to ``&random[s]``
     - The variable
   * - 205
     - ``reads(r, n)`` on an engine with ``n <= 0``
     - ``n``
   * - 1302
     - ``&random[s]`` with a name that no engine has
     - ``s``
   * - 1316
     - Assigning a file that is not an open engine
     - The file
   * - 174
     - ``r[s]`` after the engine ``r`` was closed
     - ``r``
   * - 1316
     - ``&random[s]``, for a name other than ``"engine"``, after the
       installed engine was closed
     - The engine
   * - 1316
     - Seeding through ``&random`` after the installed engine was
       closed
     - The engine
   * - 1316
     - ``?x`` after the installed engine was closed
     - None
   * - 1318
     - ``?x`` when the installed engine cannot produce bytes, or when
       an engine written in C produces a real outside ``[0,1)``
     - None
   * - 1319
     - Seeding through ``&random`` when the installed engine cannot be
       seeded or refuses the seed
     - The engine

An engine written in C that refuses the seed supplied by the
operating system at its first draw
(:ref:`section 8.4 <sec-customseed>`) raises 1319 from ``?x``, and
``read()``, ``reads()`` and ``seek()`` on it fail with
``&errornumber`` 1319.

Functions fail and set ``&errornumber`` and ``&errortext``.

.. list-table:: Failures of functions on an engine
   :header-rows: 1

   * - Number
     - ``&errortext``
     - Set when
   * - 1302
     - bad ssl attribute
     - ``open()`` is given an attribute it does not know
   * - 1311
     - unknown cryptographic algorithm or cipher
     - ``open()`` is given an unknown source or provider, a source
       this machine or build lacks, a rejected ``cipher=`` or
       ``alg=``, or an engine written in C with a missing or
       mismatched function
   * - 1316
     - invalid cryptographic operation state
     - ``open()`` is given ``op=`` other than ``rand``, a handle
       argument that is not an engine, a handle argument or
       ``"seed"`` for a source other than a DRBG, two handle
       arguments, ``"seed"`` or ``"reseed"`` without one, or both;
       ``entropy=`` is given for a source other than a DRBG or
       ``default``; ``cipher=`` or ``alg=`` is given for a source
       that does not take it; ``iv=``, ``sig=`` or ``key=`` is given;
       ``Attrib()`` is given an attribute other than ``seed=``,
       ``entropy=`` or ``reseed=``; ``write()`` is applied to an
       engine
   * - 1318
     - random bytes unavailable
     - ``read()`` or ``reads()`` cannot get bytes from the source, or
       from a DRBG's source engine when it reseeds, or an engine
       written in C refuses a read or a move forward
   * - 1319
     - random source cannot be seeded
     - ``open()`` or ``Attrib()`` is given ``seed=`` for an engine
       that cannot be seeded or refuses the seed, ``entropy=`` outside
       ``(0,1]``, or ``reseed=`` with too few bytes for a DRBG's
       strength or for a source that takes none; a DRBG cannot reseed
       from its source engine; ``read()``, ``reads()`` or ``seek()``
       reaches an engine written in C that refuses the seed the
       operating system supplies
   * - 1328
     - random source cannot move back
     - ``seek(r, n)`` is given ``n < 0`` for an engine that cannot
       move back or refuses the move

.. _sec-examples:

11. Examples
============

**Repeatable and secure draws in one program.** A simulation draws
from a seeded engine. Secret values come from a secure engine, either
as bytes read from the handle or through ``?x`` while that engine is
installed. The simulation's sequence is not affected by either.

.. code-block:: unicon

   procedure main()
      local sim, sec, words, pw, nonce
      words := ["amber", "birch", "cedar", "delta", "ember", "flint"]
      sim := open("splitmix64", "e?", "seed=2026") | stop(&errortext)
      sec := open("os", "e?") | stop(&errortext)

      &random := sim                      # a repeatable simulation
      every 1 to 5 do writes(?6, " ")
      write()

      nonce := reads(sec, 12)             # bytes from another engine
      write(*nonce)

      &random := sec                      # secure choices
      pw := ""
      every 1 to 4 do pw ||:= ?words || " "
      &random := sim
      every 1 to 5 do writes(?6, " ")     # the simulation continues
      write()
   end

prints the ten rolls of the first example in
:ref:`section 1 <sec-intro>`:

::

   2 6 3 1 4
   12
   4 1 2 3 3

**A seed that the generator in use may not accept.** A library
procedure that seeds on behalf of its caller may not know which
generator is in use. It could inspect ``&random["engine"]``
(:ref:`section 4.1 <sec-randomfields>`), but trying the seed covers
every case:

.. code-block:: unicon

   procedure seed(n)
      &error := 1
      if &random := n then &error := 0
      else write(&errout, "seed ignored: ", &errortext)
   end

   procedure main()
      seed(1)
      write(?100)
      &random := open("default", "e?") | stop(&errortext)
      seed(1)
   end

prints:

::

   73
   seed ignored: random source cannot be seeded

.. _sec-open:

12. Limitations
===============

.. _sec-bigstate:

12.1 State larger than one integer
----------------------------------

``r["state"]`` and the value of ``&random`` report the state of an
engine only when that state is one integer: ``splitmix64``, and an
engine written in C that has ``NAME_state``. ``rabbit`` and the other
engines written in C have no means to export or restore their state;
a program resumes such an engine by seeding it again and repeating
its draws, or on ``rabbit`` by seeding it again and moving through
the keystream with ``seek()``. A state attribute whose value is a
string, tagged with the engine's name so that one engine rejects the
state of another, would remove this limitation and is not
implemented.

.. _sec-noopenssl:

12.2 Build requirements
-----------------------

.. list-table::
   :header-rows: 1

   * - Facility
     - Requires
   * - Any engine
     - A build with OpenSSL
   * - OpenSSL ``EVP_RAND`` names, and ``provider=`` values that
       name an OpenSSL provider
     - OpenSSL 3 or later
   * - ``splitmix64``
     - A 64-bit build
   * - ``cpu``, ``cpuseed`` and the instruction names
     - An x86-64 processor with RDRAND and RDSEED, or a 64-bit ARM
       processor with RNDR and RNDRRS under Linux, FreeBSD or macOS
   * - Engines written in C
     - A build with OpenSSL and the foreign function interface

``os``, the CPU sources and ``splitmix64`` use nothing from
OpenSSL, and ``rabbit`` only its SHA-256 for a passphrase seed; all
of them are available only where the handles are.

12.3 Compiled programs
----------------------

Engines behave the same in programs compiled with ``iconc`` as in
the interpreter, apart from the timing of signal handlers
(:ref:`section 9 <sec-threads>`). For type inference, ``&random`` is
an integer and assignment to it has no effect on types. The
procedures that bind the C functions of an engine are reached only
by name, at run time; ``iconc`` keeps them, as it keeps every
invocable procedure. A program whose integers grow past a word, such
as ``rngbits()`` in :ref:`section 8.7 <sec-pr200>`, is compiled
with ``-fl``, which enables large integers.

.. _sec-tests:

13. Tests
=========

The examples in this report were run in the interpreter and compiled
with ``iconc``, and their output is reproduced verbatim. The test
suite verifies the following.

.. list-table::
   :header-rows: 1

   * - Tests
     - Verify
   * - ``tests/crypto``
     - Opening every source and provider, ``reads()`` and ``read()``,
       and refusal of invalid arguments. ``splitmix64`` reproduces
       the published sequence for seed 0. Engines are installed,
       replaced and removed, and the built-in generator resumes where
       it was. ``&random``, ``r["state"]`` and ``seed=`` agree, and a
       saved state resumes ``?n``, ``?0``, strings, lists and large
       integers. ``?n`` and ``?0`` stay in range. Errors 1316 and
       1319 carry the documented offending values. Reversible
       assignment and swaps restore the generator. An engine
       referenced only by ``&random`` survives garbage collection.
       Co-expressions and new threads draw from the expected engine.
       ``seek()`` moves ``splitmix64`` both ways by whole words,
       ``&random`` follows it, and other sources refuse to move back.
       ``&random[s]`` produces the installed engine and its fields,
       fails with the built-in generator, and refuses assignment,
       unknown names and a closed engine; ``reads(r, n)`` with
       ``n <= 0`` is error 205.
       DRBGs take a source engine in both roles; in the ``"seed"``
       role the same source gives the same stream for all three
       DRBGs, also after ``reseed=``; ``entropy=`` reads more bytes;
       a closed source stays with its DRBG; ``reseed=`` takes enough
       bytes for a DRBG's strength and any number on ``default``; and
       invalid sources, roles and values are refused. ``rabbit``
       reproduces the test vectors of RFC 4503, Appendix A.2; its
       seed forms give the keys and IVs of
       :ref:`section 5.2 <sec-seedsplitmix>`; ``seek()`` moves it both
       ways by bytes and refuses a move before the start of the
       keystream
   * - ``tests/thread``
     - Four threads draw from one shared ``splitmix64`` handle, and
       from one shared ``rabbit`` handle with ``?x`` and ``reads()``;
       sorted, their draws are those of one thread from the same seed.
       Four threads open DRBGs on one shared source engine, draw from
       two shared DRBGs and reseed one of them at once
   * - ``tests/ffi``
     - Engines written in C: the 64-bit Mersenne Twister reproduces
       its reference output for seed 5489; engines with only
       ``NAME_next32`` or only ``NAME_seedbytes`` receive words and
       seeds as :ref:`section 8 <sec-custom>` specifies; missing and
       mismatched functions are rejected by name; a package engine
       opens as ``pkg::NAME``; a shared handle is drawn from by
       several threads; a real outside ``[0,1)`` and a refused seed
       raise 1318 and 1319; ``NAME_bytes`` receives each read in one
       call; ``NAME_skip`` moves an engine both ways and its refusal
       fails ``seek()``; an engine without it moves forward only;
       ``NAME_state`` gives ``r["state"]``, ``&random`` follows it
       through draws and ``seek()``, and assigning it back resumes
       the sequence
   * - ``tests/rand``
     - Reference output of PR #200's Rabbit generator for six seeds,
       ``rngbits()`` included, which the Rabbit engine in
       ``tests/ffi`` reproduces exactly through ``?x``, ``reads()``
       and ``seek()``

The seeded sequences of the built-in generator are verified by the
existing tests of ``?x``, whose expected output is unchanged.

.. _sec-ack:

14. Acknowledgments
===================

Don Ward's work on loadable random number generators in PR #200
inspired this design. PR #200 made the case for choosing the generator
behind ``?x`` and for letting users add generators without rebuilding
Unicon. PR #200 also defined the library interface that engines
written in C follow, and PR #200's Rabbit generator provides the
reference output that the Rabbit engine reproduces.

References
==========

.. bibliography:: utr32.bib
