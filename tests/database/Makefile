#
# Database integration tests (MySQL / NLM / ODBC DSNs).
# Not part of top-level tests/ Makefile TESTS; run manually:
#   make -C tests/database Test
#
# The sql* tests use odbc.ini here and the SQLite3 ODBC driver
# (libsqliteodbc); they are skipped without that driver.  The others
# need data sources of their own and are always skipped.
#

include ../Makedefs

TARGETS=$(patsubst %.icn,%,$(wildcard *.icn))
ODBC_TESTS := sqlerr sqlnull sqlshare sqlstmt
HAVE_SQLITE_ODBC := $(shell odbcinst -q -d 2>/dev/null | grep -qx '\[SQLite3\]' && echo yes)
ifeq ($(HAVE_SQLITE_ODBC),yes)
SKIP := $(filter-out $(ODBC_TESTS),$(TARGETS))
export ODBCINI := $(CURDIR)/odbc.ini
else
SKIP := $(TARGETS)
endif

Test: DoTest
	-@rm -f unicontest.db

include ../Makefile.test
