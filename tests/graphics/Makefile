#
# Graphics tests that check pixels rather than look at a screen: drawing,
# colors, events, text, font sizes, image file round trips, and 3D.  The other programs
# here (gpxtest.icn and friends) are run by hand; see README.
#
# SDL graphics runs them on SDL's offscreen video driver, so it needs no
# display; 3D there needs EGL, which Linux has.  X11 needs a display:
# $DISPLAY when it is set, or else, where xvfb-run is installed, a private
# Xvfb server for each test.  3D needs GLX there; Mesa provides it in
# software.  MS Windows graphics runs the 2D tests on the desktop.  Other
# builds, and X11 with no display at all, skip the suite.
#

include ../Makedefs

GFXTESTS = gfxbasic gfxtext imgrw

# one feature after another, each between semicolons
UCFEAT := ;$(shell $(UC) -features 2>/dev/null | tr -d '\r' | tr '\n' ';')

# Xft and SDL graphics give antialiased text the classic core font sizes
ifneq ($(findstring ;Xft;,$(UCFEAT))$(findstring ;SDL graphics;,$(UCFEAT)),)
GFXTESTS += fonts
endif

# a test that waits forever must not hold up the rest
TIMEOUT := $(shell command -v timeout >/dev/null 2>&1 && echo timeout 120)

ifneq ($(findstring ;SDL graphics;,$(UCFEAT)),)
TARGETS = $(GFXTESTS)
# 3D on the offscreen driver needs EGL, as on Linux
ifneq ($(findstring ;3D graphics;,$(UCFEAT)),)
ifeq ($(filter Darwin Windows,$(TOS)),)
TARGETS += gl3d
endif
endif
TEST_ENV = SDL_VIDEODRIVER=offscreen $(TIMEOUT)
# the .wstd results are MS Windows graphics'; SDL's on MS Windows are .std
NOWSTD = yes
endif

ifneq ($(findstring ;X Windows;,$(UCFEAT)),)
ifneq ($(findstring ;3D graphics;,$(UCFEAT)),)
GFXTESTS += gl3d
endif
ifneq ($(DISPLAY),)
TARGETS = $(GFXTESTS)
TEST_ENV = $(TIMEOUT)
else
ifneq ($(shell command -v xvfb-run 2>/dev/null),)
TARGETS = $(GFXTESTS)
TEST_ENV = xvfb-run -a -s "-screen 0 1280x1024x24" $(TIMEOUT)
endif
endif
endif

# Pixel() does not read a 3D window on MS Windows, so no gl3d there
ifneq ($(findstring ;MS Windows;,$(UCFEAT)),)
TARGETS = $(GFXTESTS)
TEST_ENV = $(TIMEOUT)
endif

ifeq ($(TARGETS),)
skip:
	@echo ""
	@echo "Graphics tests need SDL graphics, X11 with a display or xvfb-run,"
	@echo "or MS Windows graphics."
	@echo "SKIP: graphics tests"

TARGETS = skip
endif

# Test must be the first goal so `make -C graphics` runs the suite.
Test: DoTest

include ../Makefile.test

# Clean and distclean also remove the programs here that are built by hand
Clean distclean: cleanprogs

cleanprogs:
	-@rm -f $(patsubst %.icn,%,$(wildcard *.icn))

.PHONY: cleanprogs
