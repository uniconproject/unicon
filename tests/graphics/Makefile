srcdir ?= .
#
# Graphics tests that check pixels rather than look at a screen: drawing,
# colors, events, text, font sizes and image file round trips.  3D tests
# are in ../opengl, but util3d, the math of the 3D library, which draws
# nothing, is here.  The other programs here (gpxtest.icn and friends) are
# run by hand; see README.
#
# SDL graphics runs them on SDL's offscreen video driver, or its dummy
# one on macOS, so it needs no display.  X11 runs each test on an Xvfb
# server of its own where Xvfb is installed, even with $DISPLAY set, since
# a desktop's window manager can move or cover the windows whose pixels the
# tests read back; without Xvfb, or with "make XVFB=", it uses $DISPLAY.
# MS Windows graphics runs the tests on the desktop.  Other builds, and
# X11 with no display at all, skip the suite.
#

include $(srcdir)/../Makedefs

GFXTESTS = gfxbasic gfxtext imgrw attrlong badpng util3d screenattr subsize \
	backspace clipboard

# one feature after another, each between semicolons
UCFEAT := ;$(shell $(UC) -features 2>/dev/null | tr -d '\r' | tr '\n' ';')

# Xft and SDL graphics give antialiased text the classic core font sizes.
# On MS Windows the sizes to keep are those of MS Windows graphics, which
# SDL graphics has there too.
ifneq ($(findstring ;MS Windows NT;,$(UCFEAT)),)
GFXTESTS += winfonts
else
ifneq ($(findstring ;Xft;,$(UCFEAT))$(findstring ;SDL graphics;,$(UCFEAT)),)
GFXTESTS += fonts
endif
endif

# the attribute utf8, which X11 and SDL graphics have
ifneq ($(findstring ;X Windows;,$(UCFEAT))$(findstring ;SDL graphics;,$(UCFEAT)),)
GFXTESTS += utf8text
endif

# graphics from several threads at once, where threads run at once; not
# on MS Windows graphics, whose window lists and labels have no lock yet
ifneq ($(findstring ;concurrent threads;,$(UCFEAT)),)
THRTESTS = gfxthreads
endif

# Event(w, t) timing out, &touch with events put on the queue, and the
# names of keys
EVTESTS = evtimeout touchq keypressed

# finger events put on SDL's queue through the foreign function interface
ifneq ($(findstring ;foreign function interface;,$(UCFEAT)),)
SDLTESTS = touchsdl touchpad
# SDL reports the gestures of a touchpad from version 3.4 on
ifeq ($(shell pkg-config --exists 'sdl3 < 3.4' 2>/dev/null && echo old),old)
SKIP += touchpad
endif
endif
# On MS Windows SDL is a part of the program, and the functions that they
# load are those of another copy, in the DLL
WINSKIP=touchsdl touchpad

# a test that waits forever must not hold up the rest
TIMEOUT := $(shell command -v timeout >/dev/null 2>&1 && echo timeout 120)
# Homebrew's coreutils has it as gtimeout
ifeq ($(TIMEOUT),)
TIMEOUT := $(shell command -v gtimeout >/dev/null 2>&1 && echo gtimeout 120)
endif

ifneq ($(findstring ;SDL graphics;,$(UCFEAT)),)
TARGETS = $(GFXTESTS) $(EVTESTS) $(SDLTESTS) $(THRTESTS)
TEST_ENV = SDL_VIDEODRIVER=offscreen $(TIMEOUT)
# On macOS the offscreen driver cannot make a window that is not hidden:
# SDL wants OpenGL for it there, and that driver's OpenGL is EGL, which
# macOS does not have.  The dummy driver makes one with nothing.
ifeq ($(TOS),Darwin)
TEST_ENV = SDL_VIDEODRIVER=dummy $(TIMEOUT)
endif
# the .wstd results are MS Windows graphics'; SDL's on MS Windows are .std
NOWSTD = yes
endif

ifneq ($(findstring ;X Windows;,$(UCFEAT)),)
GFXTESTS += nodisplay
ifneq ($(XVFB),)
# closewin asks every window on the screen to close, so not on a desktop,
# where clippeer could meet a clipboard manager
GFXTESTS += closewin clippeer
# these type and move the focus with xdotool, where there is one
ifneq ($(shell command -v xdotool 2>/dev/null),)
KEYTESTS = keyfocus keysdown
# keylayout changes the keyboard layout too
ifneq ($(shell command -v setxkbmap 2>/dev/null),)
KEYTESTS += keylayout
endif
endif
TARGETS = $(GFXTESTS) $(EVTESTS) $(KEYTESTS) $(THRTESTS)
TEST_ENV = sh $(srcdir)/../xvfb.sh $(TIMEOUT)
else
ifneq ($(DISPLAY),)
TARGETS = $(GFXTESTS) $(EVTESTS) $(THRTESTS)
TEST_ENV = $(TIMEOUT)
endif
endif
endif

# MS Windows graphics draws on the desktop
ifneq ($(findstring ;MS Windows;,$(UCFEAT)),)
TARGETS = $(GFXTESTS) $(EVTESTS)
TEST_ENV = $(TIMEOUT)
endif

ifeq ($(TARGETS),)
skip:
	@echo ""
	@echo "Graphics tests need SDL graphics, X11 with Xvfb or a display,"
	@echo "or MS Windows graphics."
	@echo "SKIP: graphics tests"

TARGETS = skip
endif

# Test must be the first goal so `make -C graphics` runs the suite.
Test: DoTest

include $(srcdir)/../Makefile.test

# Clean and distclean also remove the programs here that are built by hand
Clean distclean: cleanprogs

cleanprogs:
	-@rm -f $(patsubst %.icn,%,$(notdir $(wildcard $(srcdir)/*.icn)))

.PHONY: cleanprogs
