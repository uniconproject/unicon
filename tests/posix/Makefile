srcdir ?= .

include $(srcdir)/../Makedefs

# pty_uni needs PTY I/O and multitasking (see pty_uni.icn / runtime).  Omit when either
# feature is unavailable (e.g. --enable-thin disables multiple programs).  See feature.h:
# _PTY "pseudo terminals", _MULTITASKING "multiple programs".
SKIP=
UCFEAT := $(shell $(UC) -features 2>/dev/null)
ifneq ($(UCFEAT),)
ifeq ($(findstring pseudo terminals,$(UCFEAT)),)
SKIP += pty_uni ptyend ttyraw selectcmd
else
ifeq ($(findstring multiple programs,$(UCFEAT)),)
SKIP += pty_uni
endif
endif
# ssh needs libssh (the "secure shell" feature); skip when built without it.
ifeq ($(findstring secure shell,$(UCFEAT)),)
SKIP += ssh
endif
# badport, msghttp, msgpost, msgchunk, msgearly, msgnohost, msgpop and msgsmtp
# need the "messaging" feature (open() mode "m"), and msgearly, msgpop and
# msgsmtp run their servers in a thread.
ifeq ($(findstring messaging,$(UCFEAT)),)
SKIP += badport msghttp msgpost msgchunk msgearly msgnohost msgpop msgsmtp
else
ifeq ($(findstring concurrent threads,$(UCFEAT)),)
SKIP += msgearly msgpop msgsmtp
endif
endif
endif

TARGETS=$(patsubst %.icn,%,$(notdir $(wildcard $(srcdir)/*.icn)))

# A small string region makes ssh.icn's live checks see a collection
# during open(), so attribute values that do not survive one show up.
ssh: TEST_ENV := STRSIZE=100000

# system() converts more arguments than this has room for.
sysargs: TEST_ENV := STRSIZE=30000

# The string region of recgc fills up every few hundred records.
recgc: TEST_ENV := BLKSIZE=4000000 STRSIZE=100000
rusagegc: TEST_ENV := BLKSIZE=333333

# startpath is about running icode, and a compiled program has none.
CSKIP=startpath

IGNORE=

# Windows (WINSKIP): review case-by-case — many are skipped only because the NT runtime
# stubs POSIX pieces (see src/runtime/fxposix.ri).  Re-enable when the runtime or test is fixed.
#
#   pty_uni     Needs PTY + multitasking (SKIP above already); not Windows-specific only.
#   ptyend      The NT pty runs a command with CreateProcess, not on a pty.
#   modestr     Windows files have no permissions for the group or others.
#   ttyraw      Runs itself on a pty, and stty to see the terminal's mode.
#   execprof    Runs /bin/sh after exec() to check the Unix profiling timer.
#   tcp, udp    Use fork() for client/server; need fork on NT or rewrite with threads/one process.
#   wait        fork + wait + signals (SIGTERM, SIGSTOP); mostly Unix semantics.
#   fork        Exercises fork(); stubbed on NT (immediate fail).
#   fdup, filepair, kill, pipe-select, select
#               All use fork(); same blocker unless rewritten without fork.
#   uxsocket    Unix-domain sockets + fork; AF_UNIX differs on Windows (and fork).
#   rusage      getrusage() stubbed on NT (fail); needs a Windows implementation or skip.
#   select-io is enabled on Windows: CRT &input / files use findactivecrt().
#   sockline    fork() for the writer, and fcntl() for non-blocking mode.
#   pktinfo     pktinfo=yes (destination address/TTL on receive) needs recvmsg();
#               not implemented on NT, where the attribute fails.
#   sockreads   Uses filepair().
#   sysshell    Commands for a POSIX shell.
#   sysargs     A command line longer than Windows takes.
#   iconxbeside Tests the Unix shell header of icode files only.
#   crypt       There is no crypt() on NT.
#   trapsig     fork() and SIGUSR1.
#   trapedge    fork(), kill() and SIGUSR1/SIGURG.
#   selectsig   fork(), kill(), SIGPROF and SIGUSR1.
#   sockreuse   Checks the UNIX listener defaults (reuseaddr=yes) and the
#               UNIX text of EADDRINUSE.
#
WINSKIP=pty_uni ptyend ttyraw execprof tcp wait fork fdup filepair kill pipe-select select udp uxsocket rusage rusagegc pktinfo sockline sockreads iconxbeside trapsig trapedge selectsig sockreuse crypt sysshell sysargs modestr

BSDSKIP=pty_uni

# There is no crypt() on Android, where uname -s says Linux.
ifneq ($(filter Android,$(shell uname -o 2>/dev/null))$(ANDROID_ROOT),)
SKIP += crypt
endif

# default is to run all tests, using icont
Test:  DoTest


include $(srcdir)/../Makefile.test


Icont Test-icont:
		IC=icont sh Test-icont icont

Iconc Test-iconc:
		IC=iconc sh Test-icont icont



