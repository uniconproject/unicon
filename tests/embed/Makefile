srcdir ?= .
#
# libunicon: the run-time system as a library, called from C
# programs and from Python.  Configure with --enable-libunicon to build
# it; without it the suite is skipped.
#

include $(srcdir)/../Makedefs

CC ?= cc

LIBDIR := $(abspath ../../rt/lib)
INCDIR := $(abspath ../../rt/include)
export LIBUNICON := $(LIBDIR)/libunicon.so
# what a program that links libunicon needs, such as a sanitizer
LINKFLAGS := $(shell cat $(LIBDIR)/libunicon.flags 2>/dev/null)
# A sanitizer's run-time library has to be loaded first, so python3,
# which is not built with it, gets it preloaded.
SANLIB := $(if $(findstring -fsanitize=thread,$(LINKFLAGS)),libtsan.so,$(if $(findstring -fsanitize=address,$(LINKFLAGS)),libasan.so))
export PYPRELOAD := $(if $(SANLIB),$(shell $(CC) -print-file-name=$(SANLIB)))

ifneq ($(wildcard $(LIBUNICON)),)
TARGETS=basic report unicode hthreads uthreads robust run python shared fromunicon fromthreads
ifeq ($(shell command -v python3),)
SKIP+=python
endif
# fromunicon and fromthreads call libexported.so from a Unicon program
# through the foreign function interface.
ifeq ($(shell $(UC) -features | grep -o "foreign function interface"),)
SKIP+=fromunicon fromthreads
else ifeq ($(shell $(UC) -features | grep -o "concurrent threads"),)
SKIP+=fromthreads
endif
else
skip:
	@echo "\nlibunicon is not built (configure --enable-libunicon)"
	@echo "SKIP: embed test\n"

TARGETS=skip
endif

# Test must be the first goal so `make -C embed` runs the suite.
Test: DoTest

include $(srcdir)/../Makefile.test

ifneq ($(TARGETS),skip)
$(TARGETS): embedlib
endif

basic: host_basic
report: host_report
unicode: host_unicode
hthreads: host_hthreads
uthreads: host_uthreads
robust: host_robust libnested.so
run: host_run runprog
shared: host_shared
fromunicon fromthreads: libexported.so
python shared fromunicon run: libconv.so

# shared runs the translator; UCI is relative to this directory
export EMBED_UC := $(UCI)

# The program that the hosts load is icode, whichever way the tests
# themselves are compiled.
embedlib: $(srcdir)/embedlib.icn
	@$(UCI) -s -N -o embedlib $(srcdir)/embedlib.icn

runprog: $(srcdir)/run.icn
	@$(UCI) -s -N -o runprog $(srcdir)/run.icn

libexported.so: $(srcdir)/exported.icn
	@$(UCI) -s -N -shared -o libexported.so $(srcdir)/exported.icn

libother.so: $(srcdir)/other.icn
	@$(UCI) -s -N -shared -o libother.so $(srcdir)/other.icn

# A C function in the loadfunc convention, which the programs of
# embedlib and libexported.so load.
libconv.so: $(srcdir)/conv.c
	@$(CC) -shared -fPIC -I$(abspath $(srcdir)/../../uni/icall) -o $@ $<

# A C function in the loadfunc convention that calls back through the C
# interface, which embedlib loads.
libnested.so: $(srcdir)/nested.c
	@$(CC) $(LINKFLAGS) -shared -fPIC -I$(INCDIR) \
	   -I$(abspath $(srcdir)/../../uni/icall) -o $@ $< -L$(LIBDIR) -lunicon \
	   -Wl,-rpath,$(LIBDIR)

host_shared: $(srcdir)/host_shared.c libexported.so libother.so
	@$(CC) $(LINKFLAGS) -I$(INCDIR) -I. -o $@ $< -L. -lexported -lother \
	   -L$(LIBDIR) -lunicon \
	   -Wl,-rpath,$(LIBDIR):$(CURDIR)

host_%: $(srcdir)/host_%.c
	@$(CC) $(LINKFLAGS) -I$(INCDIR) -o $@ $< -L$(LIBDIR) -lunicon -lpthread \
	   -Wl,-rpath,$(LIBDIR)

# host_run is linked with the static library, and with what
# libunicon.libs names after it.
host_run: $(srcdir)/host_run.c $(LIBDIR)/libunicon.a
	@$(CC) $(LINKFLAGS) -I$(INCDIR) -o $@ $< $(LIBDIR)/libunicon.a \
	   $(shell cat $(LIBDIR)/libunicon.libs 2>/dev/null)

clean Clean distclean: cleanhosts
cleanhosts:
	-@rm -f $(addprefix host_,basic report unicode hthreads uthreads robust run shared)
	-@rm -f embedlib runprog libexported.so exported.h libother.so other.h
	-@rm -f libconv.so libnested.so
