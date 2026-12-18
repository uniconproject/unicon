srcdir ?= .
#
# OpenGL 3D tests, on X11 with Xvfb or a display, as for ../graphics.
# SDL graphics on Linux runs them the same way, through SDL's X11 video
# driver, all but fullscreen, which needs a window manager; with no
# display it runs gl3d on SDL's offscreen driver, whose 3D needs EGL.
# SDL graphics on macOS runs them on the Mac's display, all but fullscreen.
# Haiku has neither X11 nor EGL, so its SDL builds skip the suite too.
# The tests run with UNICON3D=fixed, the fixed-function renderer, and
# then again with UNICON3D=core, the shader-based renderer and default.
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
   text3d font3d reopen dyntex texclone mix2d3d overlay fullscreen fov frames looks \
   particles effects skybox shadows xmodel model batch state lines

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
TEST_ENV = UNICON3D=fixed SDL_VIDEODRIVER=offscreen $(TIMEOUT)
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
TEST_ENV = UNICON3D=fixed $(TIMEOUT)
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
TEST_ENV = UNICON3D=fixed $(SDLENV) sh $(srcdir)/../xvfb.sh $(TIMEOUT)
else
ifneq ($(DISPLAY),)
TARGETS = $(GLTESTS)
TEST_ENV = UNICON3D=fixed $(SDLENV) $(TIMEOUT)
endif
endif
endif

# Extra passes after the normal tests. Each waits for the pass before it.
BASE := $(TARGETS)
EXTRAS =
# On SDL, once more with UNICON_GLDIRECT=0, the way frames are shown
# where OpenGL cannot copy them straight to the window. The offscreen
# gl3d run has no window to copy to.
ifneq ($(SDLENV),)
ifeq ($(BASE),$(GLTESTS))
EXTRAS += readback
endif
endif
# Once more with the shader-based renderer, including an offscreen gl3d.
ifneq ($(filter gl3d,$(BASE)),)
EXTRAS += core
endif
TARGETS += $(EXTRAS)
CORETESTS := $(BASE)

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

# The other passes run with UNICON3D=fixed, the fixed-function
# renderer, whatever the environment says; this one with UNICON3D=core.
CORE_ENV = $(patsubst UNICON3D=fixed,UNICON3D=core,$(TEST_ENV))

# The same tests with UNICON3D=core, unless there is no OpenGL 3.3 core
# profile to be had, in which case the renderer says so and falls back.
# After readback when that pass is in the suite, for the same reason.
core: $(CORETESTS) $(filter readback,$(EXTRAS))
	@echo "With UNICON3D=core:"
	@$(UC) $(UFLAGS) $(srcdir)/gl3d.icn >/dev/null 2>&1; \
	$(CORE_ENV) ./gl3d > local/core.out 2>&1; \
	rm -f gl3d$(EXE); \
	if grep -q 'fixed-function renderer' local/core.out; \
	then echo "SKIP: no OpenGL 3.3 core profile"; \
	else $(MAKE) -s --no-print-directory \
	   TEST_ENV='$(CORE_ENV)' $(CORETESTS); fi

Clean distclean: cleanpics
clean: cleanpics

cleanpics:
	-@rm -f local/*.png local/*.gif

.PHONY: cleanpics readback core
