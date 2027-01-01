srcdir ?= .
#
# OpenGL 3D tests, on X11 with Xvfb or a display, as for ../graphics.
# SDL graphics on Linux runs them the same way, through SDL's X11 video
# driver, all but fullscreen, which needs a window manager; with no
# display it runs gl3d on SDL's offscreen driver, whose 3D needs EGL.
# SDL graphics on macOS runs them on the Mac's display, all but fullscreen.
# Haiku has neither X11 nor EGL, so its SDL builds skip the suite too.
#
# The tests open 3D windows, subwindows and 2D windows next to them and
# must run cleanly on any 3D build; gl3d checks 3D drawing by its pixels.
# Other builds skip the suite.
#

include $(srcdir)/../Makedefs

# one feature after another, each between semicolons
UCFEAT := ;$(shell $(UC) -features 2>/dev/null | tr -d '\r' | tr '\n' ';')

# a test that waits forever must not hold up the rest
TIMEOUT := $(shell command -v timeout >/dev/null 2>&1 && echo timeout 120)
# Homebrew's coreutils has it as gtimeout
ifeq ($(TIMEOUT),)
TIMEOUT := $(shell command -v gtimeout >/dev/null 2>&1 && echo gtimeout 120)
endif

# the tests in the order they run
GL3DTESTS = gl3d prims matrix texfile eye resize contents sub3d sub2don3d \
   text3d font3d shaping reopen dyntex texclone mix2d3d over2d fullscreen fov frames looks \
   particles effects skybox shadows xmodel model gltf batch stores state lines \
   seethru lights shadowlights colors attribs clones layers overlay together sections \
   shaders uniforms hidden edges fewer place parts mixing hero wrong game gametouch gamescene story world menu

# those of them whose result depends on how dense the display's pixels are
DENSETESTS = gl3d resize over2d text3d font3d shaping effects lines colors \
   overlay together shaders edges fewer story menu

# pickmodel clicks in its window with xdotool, on X11, where there is one
ifneq ($(TOS),Darwin)
ifneq ($(shell command -v xdotool 2>/dev/null),)
GL3DTESTS += pickmodel
endif
endif

ifneq ($(findstring ;X Windows;,$(UCFEAT)),)
ifneq ($(findstring ;3D graphics;,$(UCFEAT)),)
GLTESTS = $(GL3DTESTS)
endif
endif

SDLENV =
ifneq ($(findstring ;SDL graphics;,$(UCFEAT)),)
ifneq ($(findstring ;3D graphics;,$(UCFEAT)),)
ifeq ($(filter Darwin Windows Haiku,$(TOS)),)
TARGETS = gl3d
TEST_ENV = SDL_VIDEODRIVER=offscreen $(TIMEOUT)
GLTESTS = $(filter-out fullscreen,$(GL3DTESTS))
SDLENV = SDL_VIDEODRIVER=x11
endif
endif
endif

# SDL graphics on macOS draws on the Mac's own display, when the tests
# are run in a session that has one, such as a terminal's.
ifeq ($(TOS),Darwin)
ifneq ($(findstring ;SDL graphics;,$(UCFEAT)),)
ifneq ($(findstring ;3D graphics;,$(UCFEAT)),)
ifeq ($(shell launchctl managername 2>/dev/null),Aqua)
TARGETS = $(filter-out fullscreen,$(GL3DTESTS))
TEST_ENV = $(TIMEOUT)
endif
endif
endif
endif

# FreeBSD skips the suite for now: its runs fault in Mesa's GL threads,
# for a reason not yet known.
ifeq ($(TOS),FreeBSD)
GLTESTS =
TARGETS =
SDLENV =
SKIPWHY = OpenGL tests are skipped on FreeBSD for now.
endif

# Each test runs on an Xvfb server of its own where Xvfb is installed, even
# with $DISPLAY set: the tests read back what they draw, which a desktop's
# window manager or compositor can move, cover or delay.  "make XVFB="
# runs them on $DISPLAY all the same.
ifneq ($(GLTESTS),)
ifneq ($(XVFB),)
TARGETS = $(GLTESTS)
TEST_ENV = $(SDLENV) sh $(srcdir)/../xvfb.sh $(TIMEOUT)
else
ifneq ($(DISPLAY),)
TARGETS = $(GLTESTS)
TEST_ENV = $(SDLENV) $(TIMEOUT)
endif
endif
endif

# On SDL, once more after the normal tests with UNICON_GLDIRECT=0, the way
# frames are shown where OpenGL cannot copy them straight to the window.
# The offscreen gl3d run has no window to copy to.  Then those that count
# pixels, as on a display that has two by two for each one of a window.
# Then once more with UNICON_GLES=1, which draws with OpenGL ES 3.0, as
# phones do; a machine that has none skips that pass, and says so.
ifneq ($(SDLENV),)
ifeq ($(TARGETS),$(GLTESTS))
TARGETS += readback dense gles
endif
endif

ifeq ($(TARGETS),)
skip:
	@echo ""
ifneq ($(SKIPWHY),)
	@echo "$(SKIPWHY)"
else
	@echo "OpenGL tests need 3D graphics on X11 with Xvfb or a display,"
	@echo "or SDL graphics on a Mac's display."
endif
	@echo "SKIP: opengl tests"

TARGETS = skip
endif

# Test must be the first goal so `make -C opengl` runs the suite.
Test: DoTest

include $(srcdir)/../Makefile.test

$(GL3DTESTS): glsnap.u

glsnap.u: glsnap.icn
	@$(UCI) $(UFLAGS) -c $< >/dev/null 2>&1

# After the normal run. With only glsnap.u here, make -j would compile,
# run, and delete these same programs at the same time as the first run.
# That run removes each program, and this one builds and runs it again.
readback: $(GLTESTS)
	@echo "With UNICON_GLDIRECT=0:"
	@$(MAKE) -s --no-print-directory \
	   TEST_ENV='UNICON_GLDIRECT=0 $(TEST_ENV)' $(GLTESTS)

dense: readback
	@echo "With UNICON_SCALE=2:"
	@$(MAKE) -s --no-print-directory \
	   TEST_ENV='UNICON_SCALE=2 $(TEST_ENV)' $(DENSETESTS)

# After those.  esprobe opens a 3D window: its status is 0 if it has one,
# and 2 if there is no OpenGL ES 3.0 to be had here.  Anything else is a
# failure of the pass.  SDL makes the context with EGL; under Xvfb Mesa's
# EGL is told that it renders in software, as it does there anyway, or
# every test would have its warning that the server has no DRI3.
GLESENV = UNICON_GLES=1 $(if $(XVFB),LIBGL_ALWAYS_SOFTWARE=1)

gles: dense
	@echo "With UNICON_GLES=1:"
	@rm -f esprobe$(EXE) esprobe.diff; \
	$(UC) $(UFLAGS) $(srcdir)/esprobe.icn >/dev/null 2>&1; \
	$(GLESENV) $(TEST_ENV) ./esprobe > local/esprobe.out 2>&1; \
	case $$? in \
	0) $(MAKE) -s --no-print-directory \
	      TEST_ENV='$(GLESENV) $(TEST_ENV)' $(GLTESTS);; \
	2) echo "SKIP: opengl tests with UNICON_GLES=1 (no OpenGL ES 3.0 here)";; \
	*) echo "[Testing esprobe]... FAIL"; \
	   cp local/esprobe.out esprobe.diff;; \
	esac; \
	rm -f esprobe$(EXE)

Clean distclean: cleanpics
clean: cleanpics

cleanpics:
	-@rm -f local/*.png local/*.gif

.PHONY: cleanpics readback dense gles
