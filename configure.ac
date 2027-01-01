AC_PREREQ([2.69])
LT_PREREQ(2.4.6)

m4_define([unicon_version],[m4_esyscmd_s([config/scripts/version.sh "version"])])
AC_INIT([Unicon],[unicon_version],[jeffery@unicon.org],[unicon],[http://www.unicon.org])

AC_CANONICAL_HOST

AH_TOP([#ifndef __AUTO_CONFIG_H
#define __AUTO_CONFIG_H])
AH_BOTTOM([#endif          /* __AUTO_CONFIG_H  */])

# not needed yet
#AC_CANONICAL_BUILD
#AC_CANONICAL_TARGET

case $host_cpu in
    *armv7* | *armv6* | *armv8l* | *aarch32*)
        unicon_cpu="arm_32"
        ARCHBITS="32"
        AC_DEFINE([ARM], [1], [ARM platform])
        ;;
    *armv8* | *aarch64*)
        unicon_cpu="arm_64"
        ARCHBITS="64"
        AC_DEFINE([ARM], [1], [ARM platform])
        ;;
    *riscv64*)
        unicon_cpu="riscv_64"
        ARCHBITS="64"
        AC_DEFINE([RISCV], [1], [RISC-V platform])
        ;;
    *i386* | *i686*)
        unicon_cpu="x86_32"
        ARCHBITS="32"
        AC_DEFINE([X86], [1], [X86 platform])
        ;;
    *powerpc64* | *ppc64*)
        unicon_cpu="ppc64"
        ARCHBITS="64"
        AC_DEFINE([PPC64], [1], [PowerPC 64 platform])
        ;;
    *powerpc* | *ppc*)
        unicon_cpu="ppc"
        ARCHBITS="32"
        AC_DEFINE([PPC], [1], [PowerPC platform])
        ;;
    *)
        unicon_cpu="$host_cpu"
        ARCHBITS="64"
        ;;
esac

unicon_osdist=$OSDIST
unicon_osrel=$OSREL

case $host_os in
     *linux*)
        unicon_os="linux"
        case $host_os in
           *android*) unicon_android=yes ;;
        esac
        # if dist/version are not set, try to guess them; the files
        # in /etc describe the build machine in a cross build
        if test x$unicon_osdist = x -a x$unicon_android = xyes ; then
            unicon_osdist=Android
        elif test "x${with_native_unicon:-no}" != xno ; then
            :
        elif test x$unicon_osdist = x ; then
            if test -f /etc/os-release ; then
               . /etc/os-release
               unicon_osdist=$NAME
               unicon_osrel=$VERSION_ID
            elif type lsb_release >/dev/null 2>&1; then
               unicon_osdist=$(lsb_release -si)
               unicon_osrel=$(lsb_release -sr)
            elif test -f /etc/lsb-release ; then
               . /etc/lsb-release
               unicon_osdist=$DISTRIB_ID
               unicon_osrel=$DISTRIB_RELEASE
            elif test -f /etc/debian_version ; then
               unicon_osdist=Debian
               unicon_osrel=$(cat /etc/debian_version)
            fi
        fi

        AC_DEFINE([UNIX], [1], [Unix platform])

        case $host_os in
           *musl*)
            AC_DEFINE([__MUSL__], [1], [MUSL C Library])
            MUSLFLG="-D__MUSL__"
            CFLAGS="-fno-pie $CFLAGS"
            LDFLAGS=" -no-pie $LDFLAGS"
            ;;
         esac

        ;;
     *solaris*)
        unicon_os="solaris"
        AC_DEFINE([UNIX], [1], [Unix platform])
        AC_DEFINE([SOLARIS], [1], [Solaris OS])
        AC_DEFINE([SUN], [1], [Sun platform])
        ;;
     *aix*)
        unicon_os="aix"
        AC_DEFINE([UNIX], [1], [Unix platform])
        ;;
     *openbsd*)
        unicon_os="openbsd"
	AC_DEFINE([UNIX], [1], [Unix platform])
	AC_DEFINE([OpenBSD], [1], [OpenBSD OS])
        ;;
     *haiku*)
        unicon_os="haiku"
        AC_DEFINE([UNIX], [1], [Unix platform])
        # Sockets are in libnetwork, not libc. HaikuPorts builds POSIX
        # libraries (OpenSSL, libssh) with positive errno values;
        # libposix_error_mapper translates libroot's negative codes so
        # those libraries and this build agree.
        CPPFLAGS="$CPPFLAGS -DB_USE_POSITIVE_POSIX_ERRORS"
        LIBS="-lposix_error_mapper -lnetwork ${LIBS}"
        if test x$unicon_osdist = x ; then
            unicon_osdist=Haiku
            unicon_osrel=`uname -v 2>/dev/null | sed 's/ .*//'`
        fi
        ;;
     *bsd*)
        # freebsd for now
        unicon_os="freebsd"
        AC_DEFINE([UNIX], [1], [Unix platform])
        AC_DEFINE([FreeBSD], [1], [FreeBSD OS])
        ;;
     *darwin*)
        unicon_os="macos"
        AC_DEFINE([UNIX], [1], [Unix platform])
        AC_DEFINE([MacOS], [1], [Mac OS])
        ;;
     *cygwin* | *mingw* | *msys*)
        unicon_os="windows"
        AC_DEFINE([Windows], [1], [Windows platform])
        ;;
esac

unicon_host="$unicon_cpu"_"$unicon_os"

echo "##########################################"
echo "Configuring Unicon Host: $unicon_host"
echo "##########################################"

AC_ARG_WITH([native-unicon],
	[AS_HELP_STRING([--with-native-unicon=DIR],
		[Cross build (with --host and --enable-libunicon): build libunicon alone, running the urtt in DIR/bin, the build directory of a Unicon built for this machine])],
		[native_unicon=$withval], [native_unicon=])
AC_ARG_ENABLE([graphics],
	[AS_HELP_STRING([--disable-graphics], [No graphics subsystem])],
			[graphics=$enableval], [graphics=on])
AC_ARG_ENABLE([graphics3d],
	[AS_HELP_STRING([--disable-graphics3d], [No 3D graphics support])],
		        [graphics3d=$enableval], [graphics3d=on])
AC_ARG_ENABLE([sdl-graphics],
	[AS_HELP_STRING([--enable-sdl-graphics], [2D graphics through SDL3 instead of X11 (default on macOS, and elsewhere but MS Windows when X11 is missing and SDL3 is found)])],
		        [sdlgraphics=$enableval], [sdlgraphics=auto])
AC_ARG_WITH([graphics-libs],
	[AS_HELP_STRING([--with-graphics-libs=static|shared],
		[Link SDL3 and FreeType into the executable (Windows only, the default there), or use their shared libraries.])],
		[graphics_libs=$withval], [graphics_libs=auto])
AC_ARG_ENABLE([multiprograms],
	[AS_HELP_STRING([--disable-multiprograms], [No multi programs support])],
			[multiprograms=$enableval], [multiprograms=on])
AC_ARG_ENABLE([native-coswitch],
	[AS_HELP_STRING([--disable-native-coswitch], [Use pthread-based coswitch instead of native rswitch (asm/C)])],
			[native_coswitch=$enableval], [native_coswitch=yes])
AC_ARG_ENABLE([concurrency],
	[AS_HELP_STRING([--disable-concurrency], [No concurrent thread support])],
			[concurrency=$enableval], [concurrency=on])
AC_ARG_ENABLE([pattern],
	[AS_HELP_STRING([--disable-pattern], [No pattern type support])],
			[pattern=$enableval], [pattern=on])
AC_ARG_ENABLE([database],
	[AS_HELP_STRING([--disable-database], [No database support])],
			[database=$enableval], [database=on])
AC_ARG_ENABLE([ssl],
	[AS_HELP_STRING([--disable-ssl], [No SSL support])],
			[ssl=$enableval], [ssl=on])
AC_ARG_ENABLE([ssh],
	[AS_HELP_STRING([--disable-ssh], [No SSH support])],
			[ssh=$enableval], [ssh=on])

AC_ARG_ENABLE([ffi],
	[AS_HELP_STRING([--disable-ffi], [No foreign function interface (libffi)])],
			[ffi=$enableval], [ffi=on])
AC_ARG_ENABLE([audio],
	[AS_HELP_STRING([--disable-audio], [No audio support])],
			[audio=$enableval], [audio=on])
AC_ARG_ENABLE([voip],
	[AS_HELP_STRING([--disable-voip], [No VOIP support])],
			[voip=$enableval], [voip=on])
AC_ARG_ENABLE([plugins],
	[AS_HELP_STRING([--disable-plugins], [No loadfunc or plugins support])],
			[plugins=$enableval], [plugins=on])
AC_ARG_ENABLE([libunicon],
	[AS_HELP_STRING([--enable-libunicon], [Also build libunicon, the run-time system as a library that C programs and other languages call (iconx is unaffected)])],
			[libunicon=$enableval], [libunicon=no])

AC_ARG_ENABLE([iconc],
	[AS_HELP_STRING([--disable-iconc], [Don't build Unicon Compiler (Iconc/Uniconc)])],
			[iconc=$enableval], [iconc=on])

AC_ARG_ENABLE([stdc],
	[AS_HELP_STRING([--disable-stdc], [Disable the default std C compiler option])],
			[stdc=$enableval], [stdc=on])

AC_ARG_ENABLE([iconcurrency],
	[AS_HELP_STRING([--disable-iconcurrency], [No thread support in the Unicon compiler (default: same as the interpreter)])],
			[coniconc=$enableval], [coniconc=])
AC_ARG_ENABLE([ovld],
	[AS_HELP_STRING([--enable-ovld], [Enable operator overloading])],
			[ovld=yes], [ovld=no])
AC_ARG_ENABLE([inline-generators],
	[AS_HELP_STRING([--disable-inline-generators], [Run to-by and ! as C functions on the C stack])],
			[inlinegen=$enableval], [inlinegen=yes])
AC_ARG_ENABLE([unicode],
	[AS_HELP_STRING([--enable-unicode], [Native Unicode string support])],
			[unicode=$enableval], [unicode=no])

AC_ARG_ENABLE([udbtools],
	[AS_HELP_STRING([--enable-udbtools], [Enable Unicon debugger tools])],
			[udbtools=yes], [udbtools=no])

AC_ARG_ENABLE([progs],
	[AS_HELP_STRING([--enable-progs], [Enable Unicon programs])],
			[progs=yes], [progs=no])

AC_ARG_ENABLE([verbosebuild],
	[AS_HELP_STRING([--enable-verbosebuild], [Show full CC build lines with all compiler arguments])],
			[verbosebuild=yes], [verbosebuild=no])

AC_ARG_ENABLE([doc],
	[AS_HELP_STRING([--enable-doc], [Add makefile rule to build documentation])],
			[doc=yes], [doc=no])
AC_ARG_ENABLE([htmldoc],
	[AS_HELP_STRING([--enable-htmldoc], [Add makefile rule to html documentation])],
			[htmldoc=yes], [htmldoc=no])

AC_ARG_ENABLE([thin],
	[AS_HELP_STRING([--enable-thin], [Do a minimalist build disabling non critical features])],
			[thin=yes], [thin=no])

AC_ARG_ENABLE([debug],
	[AS_HELP_STRING([--enable-debug], [Add debugging symbols])],
			[debug=yes], [debug=no])
AC_ARG_ENABLE([debugheap],
	[AS_HELP_STRING([--enable-debugheap], [Enable advanced heap debugging ])],
			[debugheap=yes], [debugheap=no])
AC_ARG_ENABLE([verifyheap],
	[AS_HELP_STRING([--enable-verifyheap], [Enable advanced heap verification])],
			[verifyheap=yes], [verifyheap=no])
AC_ARG_ENABLE([devmode],
	[AS_HELP_STRING([--enable-devmode], [Developer mode: turn on warnings and debugging options])],
			[devmode=$enableval], [devmode=no])

AC_ARG_ENABLE([werror],
	[AS_HELP_STRING([--enable-werror], [Change compiler warnings to errors])],
			[werror=yes], [werror=no])
AC_ARG_ENABLE([warnings],
	[AS_HELP_STRING([--enable-warnings], [Turn on most types of compiler warnings])],
			[warn=yes], [warn=no])
AC_ARG_ENABLE([asan],
	[AS_HELP_STRING([--enable-asan], [Enable AddressSanitizer (-fsanitize=address); use with --enable-debug for symbols; uses -O1 when CFLAGS is unset and debug is off])],
			[asan=$enableval], [asan=no])
AC_ARG_ENABLE([tsan],
	[AS_HELP_STRING([--enable-tsan], [Enable ThreadSanitizer (-fsanitize=thread); incompatible with --enable-asan; use with --enable-debug for symbols; uses -O1 when CFLAGS is unset and debug is off])],
			[tsan=$enableval], [tsan=no])
AC_ARG_ENABLE([ubsan],
	[AS_HELP_STRING([--enable-ubsan], [Enable UndefinedBehaviorSanitizer (-fsanitize=undefined); may be combined with --enable-asan or --enable-tsan])],
			[ubsan=$enableval], [ubsan=no])
AC_ARG_ENABLE([msan],
	[AS_HELP_STRING([--enable-msan], [Enable MemorySanitizer (-fsanitize=memory); incompatible with ASan/TSan/HWASan; typically needs an MSan-instrumented libc; uses -O1 when CFLAGS is unset and debug is off])],
			[msan=$enableval], [msan=no])
AC_ARG_ENABLE([hwasan],
	[AS_HELP_STRING([--enable-hwasan], [Enable HardwareAssisted AddressSanitizer (-fsanitize=hwaddress); AArch64-oriented alternative to ASan; incompatible with ASan/TSan/MSan])],
			[hwasan=$enableval], [hwasan=no])
AC_ARG_ENABLE([pgo],
	[AS_HELP_STRING([--enable-pgo], [Build iconx with profile-guided optimization (gcc only): make builds an instrumented iconx, runs the test suite to train it, then rebuilds iconx with the profile])],
			[pgo=$enableval], [pgo=no])

AC_ARG_ENABLE([uniconx],
	[AS_HELP_STRING([--enable-uniconx], [Change executable names to co-exist with Icon])],
			[uniconx=$enableval], [uniconx=no])


# Save flags.  A cross build makes every check with the user's CFLAGS,
# which may name the machine it is for.  Otherwise the checks after those
# of the compiler itself start from none.
orig_cflags="${CFLAGS:-}"
CFLAGS="$orig_cflags"
orig_cxxflags="${CXXFLAGS:-}"
CXXFLAGS=""
AC_LANG([C])
AC_USE_SYSTEM_EXTENSIONS
AC_CONFIG_SRCDIR([src/runtime/imain.r])
if test "x$srcdir" != "x." && test -f "$srcdir/config.status"; then
  AC_MSG_ERROR([$srcdir is configured for a build in the source tree; run "make distclean" there first])
fi
AC_PROG_CC
cross_cflags=
if test "x${with_native_unicon:-no}" != xno; then
  cross_cflags="$orig_cflags"
fi
CFLAGS="$cross_cflags"
dnl Discover CXX before any AC_CXXFLAG; otherwise autoconf inlines AC_PROG_CXX at the
dnl first C++ compile with empty CXXFLAGS and later resets CXXFLAGS to defaults.
dnl Do not set CXXFLAGS from orig_cxxflags here (matches CFLAGS): user flags are appended
dnl once after AC_CXXFLAG probes; a pre-restore would duplicate them at the final append.
given_cxx="${CXX:-${CCC:-}}"
AC_PROG_CXX
# Without a C++ compiler for the host, given or found, a cross build has
# none: the build machine's own would make objects that the library cannot
# hold.
if test "x${with_native_unicon:-no}" != xno -a "x$given_cxx$ac_cv_prog_CXX" = x; then
  CXX=
  GXX=
fi
if test "z$orig_cxxflags" = "z" ; then
  CXXFLAGS=""
fi
# Try CC 11
ac_cc="$CC"

if  test "x$stdc" = "xon" ; then
   AC_CFLAG([-std=c11])
else
   if test "x$stdc" = "xyes" ; then
      AC_CFLAG([-std=c11],[AC_MSG_ERROR("-std=c11 is required but not available")], [ CFLAGS="$CFLAGS -std=c11" ])
   else
      if ! test "x$stdc" = "xno" ; then
         AC_CFLAG([-std=$stdc],[AC_MSG_ERROR("-std=$stdc is required but not available")], [ CFLAGS="$CFLAGS -std=$stdc" ])
      fi
   fi
fi

# Unicon needs C11.
AC_CACHE_CHECK([whether the C compiler supports C11], [ac_cv_c11],
  [AC_COMPILE_IFELSE([AC_LANG_SOURCE([[
#if !defined(__STDC_VERSION__) || __STDC_VERSION__ < 201112L
#error C11 is required
#endif
int main(void) { return 0; }
]])], [ac_cv_c11=yes], [ac_cv_c11=no])])
if test "x$ac_cv_c11" != "xyes" ; then
   AC_MSG_ERROR([Unicon needs a C compiler that supports C11])
fi

# try to add -m32 or -m64, but not in a cross build: its compiler knows the
# machine, and clang takes -m64 as another one than a 32-bit --target
ARCHFLAG=
if test "x${with_native_unicon:-no}" = xno; then
ARCHFLAG="-m$ARCHBITS"
AC_CFLAG([$ARCHFLAG],[
			 ARCHFLAG=""
             ], [
			 CFLAGS="$CFLAGS $ARCHFLAG"
			 LDFLAGS="$LDFLAGS $ARCHFLAG"
			 ASFLAGS="$ASFLAGS $ARCHFLAG"
			 CXXFLAGS="$CXXFLAGS $ARCHFLAG"
			 ] )
fi

if test x"$verbosebuild" = x"yes" ; then
  CMNT="#"
  SLNT=
  DASHS=
else
  CMNT=
  SLNT="@"
  DASHS="-s"
fi

if test x"$uniconx" = x"yes" ; then
  AC_DEFINE([UniconX], [1], [Avoid naming conflicts with Icon])
  UNICONX=uniconx
  UNICONWX=wuniconx
  UNICONC=uniconc
  UNICONT=unicont
  UNICONWT=wunicont
else
  UNICONX=iconx
  UNICONWX=wiconx
  UNICONC=iconc
  UNICONT=icont
  UNICONWT=wicont
fi

if test x"$devmode" = x"yes" || test x"$devmode" = x"all"; then
  debug=yes
  warn=yes
  AC_DEFINE([DEVELOPMODE], [1], [Developer Mode])
  if test x"$devmode" = x"all"; then
   debugheap=yes
   verifyheap=yes
  fi
fi

if test x"$debugheap" = x"yes" ; then
  AC_DEFINE([DebugHeap], [1], [Debug Heap])
  debugheapreport="DebugHeap"
fi

if test x"$verifyheap" = x"yes" ; then
  AC_DEFINE([VerifyHeap], [1], [Verify Heap])
    verifyheapreport="VerifyHeap"
fi

dnl At most one of address / thread / memory / hardware address sanitizers.
sancount=0
test x"$asan" = x"yes" && sancount=`expr $sancount + 1`
test x"$tsan" = x"yes" && sancount=`expr $sancount + 1`
test x"$msan" = x"yes" && sancount=`expr $sancount + 1`
test x"$hwasan" = x"yes" && sancount=`expr $sancount + 1`
if test "$sancount" -gt 1 ; then
  AC_MSG_ERROR([Only one of --enable-asan, --enable-tsan, --enable-msan, or --enable-hwasan may be enabled. --enable-ubsan may be combined with one of them.])
fi

if test x"$udbtools" = x"yes" ; then
  UDBTOOLS=udbtools
fi

if test x"$progs" = x"yes" ; then
  UNIPROGS=progs
fi

# honor custom flags
dnl -O1 recommended when using heavyweight sanitizers (asan/tsan/msan/hwasan) and CFLAGS was not preset.
if test "z$orig_cflags" = "z"; then
  if test x"$debug" = x"yes" ; then
     AC_CFLAG([-g])
     if test x"$asan" = x"yes" || test x"$tsan" = x"yes" || \
        test x"$msan" = x"yes" || test x"$hwasan" = x"yes" ; then
       AC_CFLAG([-O1])
     else
       AC_CFLAG([-O0])
     fi
  elif test x"$asan" = x"yes" || test x"$tsan" = x"yes" || \
       test x"$msan" = x"yes" || test x"$hwasan" = x"yes" ; then
     AC_CFLAG([-O1])
  else
    AC_CFLAG([-O2], [
    AC_CFLAG([-Os])
    ])
  fi
fi
if test "z$orig_cxxflags" = "z"; then
  if test x"$debug" = x"yes" ; then
     AC_CXXFLAG([-g])
     if test x"$asan" = x"yes" || test x"$tsan" = x"yes" || \
        test x"$msan" = x"yes" || test x"$hwasan" = x"yes" ; then
       AC_CXXFLAG([-O1])
     else
       AC_CXXFLAG([-O0])
     fi
  elif test x"$asan" = x"yes" || test x"$tsan" = x"yes" || \
       test x"$msan" = x"yes" || test x"$hwasan" = x"yes" ; then
     AC_CXXFLAG([-O1])
  else
    AC_CXXFLAG([-O2], [
    AC_CXXFLAG([-Os])
    ])
  fi
fi

# Held until after the last test that runs a program. AC_CFLAG keeps a flag
# it accepts, and AC_CHECK_SIZEOF then runs an instrumented binary. One linked
# with -lnsl can spin in AddressSanitizer's SEGV handler, so configure never
# returns. The third argument restores CFLAGS and remembers the flag instead.
san_cflags=
san_cxxflags=
san_ldflags=

if test x"$asan" = x"yes" ; then
  AC_CFLAG([-fsanitize=address],
    [AC_MSG_ERROR([AddressSanitizer (-fsanitize=address) is not supported by $CC])],
    [san_cflags="$san_cflags -fsanitize=address"])
  AC_CXXFLAG([-fsanitize=address],
    [AC_MSG_ERROR([AddressSanitizer (-fsanitize=address) is not supported by $CXX])],
    [san_cxxflags="$san_cxxflags -fsanitize=address"])
  san_ldflags="$san_ldflags -fsanitize=address"
  # gcc 12's libasan places its shadow for a limited ASLR range. A PIE
  # executable that lands outside that range loops in AddressSanitizer's
  # SEGV handler at startup (DEADLYSIGNAL). -no-pie holds the executable at
  # a fixed address. PLUGIN_LDFLAGS drops this flag for shared libraries.
  case $host_os in
    linux*) san_ldflags="$san_ldflags -no-pie" ;;
  esac
fi

if test x"$tsan" = x"yes" ; then
  AC_CFLAG([-fsanitize=thread],
    [AC_MSG_ERROR([ThreadSanitizer (-fsanitize=thread) is not supported by $CC])],
    [san_cflags="$san_cflags -fsanitize=thread"])
  AC_CXXFLAG([-fsanitize=thread],
    [AC_MSG_ERROR([ThreadSanitizer (-fsanitize=thread) is not supported by $CXX])],
    [san_cxxflags="$san_cxxflags -fsanitize=thread"])
  san_ldflags="$san_ldflags -fsanitize=thread"
  AC_DEFINE([ThreadSanitizer], [1], [Define if built with ThreadSanitizer (--enable-tsan).])
fi

if test x"$msan" = x"yes" ; then
  AC_CFLAG([-fsanitize=memory],
    [AC_MSG_ERROR([MemorySanitizer (-fsanitize=memory) is not supported by $CC])],
    [san_cflags="$san_cflags -fsanitize=memory"])
  AC_CXXFLAG([-fsanitize=memory],
    [AC_MSG_ERROR([MemorySanitizer (-fsanitize=memory) is not supported by $CXX])],
    [san_cxxflags="$san_cxxflags -fsanitize=memory"])
  san_ldflags="$san_ldflags -fsanitize=memory"
fi

if test x"$hwasan" = x"yes" ; then
  AC_CFLAG([-fsanitize=hwaddress],
    [AC_MSG_ERROR([HardwareAssisted AddressSanitizer (-fsanitize=hwaddress) is not supported by $CC])],
    [san_cflags="$san_cflags -fsanitize=hwaddress"])
  AC_CXXFLAG([-fsanitize=hwaddress],
    [AC_MSG_ERROR([HardwareAssisted AddressSanitizer (-fsanitize=hwaddress) is not supported by $CXX])],
    [san_cxxflags="$san_cxxflags -fsanitize=hwaddress"])
  san_ldflags="$san_ldflags -fsanitize=hwaddress"
fi

if test x"$ubsan" = x"yes" ; then
  AC_CFLAG([-fsanitize=undefined],
    [AC_MSG_ERROR([UndefinedBehaviorSanitizer (-fsanitize=undefined) is not supported by $CC])],
    [san_cflags="$san_cflags -fsanitize=undefined"])
  AC_CXXFLAG([-fsanitize=undefined],
    [AC_MSG_ERROR([UndefinedBehaviorSanitizer (-fsanitize=undefined) is not supported by $CXX])],
    [san_cxxflags="$san_cxxflags -fsanitize=undefined"])
  san_ldflags="$san_ldflags -fsanitize=undefined"
fi

if test x"$warn" = x"yes" ; then
  AC_CFLAG([-Wall])
  AC_CFLAG([-Wno-missing-braces])
  AC_CXXFLAG([-Wall])
  AC_CXXFLAG([-Wno-missing-braces])
fi


#if test x"$devmode" = x"yes" ; then
#  AC_CFLAG([-Wmissing-prototypes])
#  AC_CFLAG([-Wmissing-declarations])
#fi

# We always want these CFLAGS if available; the second one is necessary for a stable runtime
AC_CFLAG([-fno-omit-frame-pointer])

AC_CFLAG([-fno-strict-aliasing])
AC_CXXFLAG([-fno-omit-frame-pointer])
AC_CXXFLAG([-fno-strict-aliasing])

# interp_0's speed depends on where its opcode cases land: the CPU fetches
# code and predicts branches by address, so an unrelated change elsewhere
# in iconx can shift the interpreter and cost or win several percent.
# Starting every case on a 64-byte boundary, the size of a cache line on
# most CPUs, keeps the interpreter's timing steady across builds.  Only
# interp.r gets it.  clang has no -falign-labels and warns about it, which
# -Werror turns into a failed test; it aligns the targets of loops instead.
INTERP_CFLAGS=
AC_CFLAG([-Werror -falign-labels=64],
   [AC_CFLAG([-Werror -falign-loops=64], [], [INTERP_CFLAGS="-falign-loops=64"])],
   [INTERP_CFLAGS="-falign-labels=64"])
AC_SUBST([INTERP_CFLAGS])

if test x"$CC" = x"clang" || test x"$unicon_os" = x"macos" || test x"$unicon_os" = x"freebsd" || test x"$unicon_android" = x"yes" ; then
   AC_CFLAG([-Werror -Wno-parentheses-equality], [], [CFLAGS="$CFLAGS -Wno-parentheses-equality"])
   AC_CXXFLAG([-Werror -Wno-parentheses-equality], [], [CXXFLAGS="$CXXFLAGS -Wno-parentheses-equality"])
fi

# Warning suppressions for iconc-generated C only (not Unicon's own CFLAGS).
# -Wno-parentheses-equality is repeated here because the gate above only
# matches CC=clang literally (not clang-18, /usr/bin/clang, ...).
ICONCCFLAGS=
AC_CFLAG([-Werror -Wno-parentheses-equality], [], [ICONCCFLAGS="$ICONCCFLAGS -Wno-parentheses-equality"])
AC_CFLAG([-Werror -Wno-deprecated-non-prototype], [], [ICONCCFLAGS="$ICONCCFLAGS -Wno-deprecated-non-prototype"])
AC_CFLAG([-Werror -Wno-unused-value], [], [ICONCCFLAGS="$ICONCCFLAGS -Wno-unused-value"])
AC_CFLAG([-Werror -Wno-unused-variable], [], [ICONCCFLAGS="$ICONCCFLAGS -Wno-unused-variable"])
AC_CFLAG([-Werror -Wno-return-type], [], [ICONCCFLAGS="$ICONCCFLAGS -Wno-return-type"])

#if test x"${enable_werror}" = x"yes" ; then
#  WERROR="-Werror"
#fi

#AC_USE_SYSTEM_EXTENSIONS

AC_PROG_CPP
AC_PROG_RANLIB
AC_CHECK_TOOL([AR], [ar], [ar])
AC_CHECK_LIB(socket, socket)
# libc already provides gethostbyname on Linux. Linking -lnsl there pulls in
# libnsl and libtirpc; an AddressSanitizer executable linked with those
# libraries can spin in the sanitizer's SEGV handler. Solaris still gets -lnsl.
AC_SEARCH_LIBS([gethostbyname], [nsl])

# libunwind, where it is installed, walks and names the C stack that a
# fault outside Unicon code prints (src/common/cstack.c), static
# functions included.  macOS has it in libSystem; elsewhere it may be
# -lunwind.  Without it, the compiler's unwinder and dladdr() are used.
# MS Windows prints no C stack, so it does not link the library.
AC_CACHE_CHECK([for libunwind], [ac_cv_libunwind],
  [ac_cv_libunwind=no
   ac_save_LIBS=$LIBS
   for ac_lib in "" -lunwind; do
      test "x$unicon_os" = "xwindows" && break
      LIBS="$ac_lib $ac_save_LIBS"
      AC_LINK_IFELSE([AC_LANG_PROGRAM([[#define UNW_LOCAL_ONLY
#include <libunwind.h>]], [[unw_context_t uc;
unw_cursor_t c;
unw_word_t off;
char name[64];
unw_getcontext(&uc);
unw_init_local(&c, &uc);
while (unw_step(&c) > 0)
   if (!unw_is_signal_frame(&c))
      unw_get_proc_name(&c, name, sizeof name, &off);]])],
        [ac_cv_libunwind=${ac_lib:-yes}; break])
   done
   LIBS=$ac_save_LIBS])
if test "x$ac_cv_libunwind" != "xno" ; then
   AC_DEFINE([HAVE_LIBUNWIND], [1],
      [Define to 1 to print the C stack of a fault with libunwind.])
   if test "x$ac_cv_libunwind" != "xyes" ; then
      LIBS="$ac_cv_libunwind $LIBS"
   fi
fi

AC_CHECK_HEADERS(errno.h netdb.h unistd.h strings.h arpa/inet.h net/errno.h \
		 stdlib.h string.h fcntl.h memory.h sys/file.h sys/resource.h \
                 netinet/in.h sys/errno.h sys/socket.h sys/types.h)

AC_CHECK_SIZEOF(int)
AC_CHECK_SIZEOF(long int)
AC_CHECK_SIZEOF(long long int)
AC_CHECK_SIZEOF(int *)

AC_C_BIGENDIAN
AC_C_CONST
AC_TYPE_SIZE_T
AC_FUNC_ALLOCA
AC_TYPE_OFF_T

AC_CHECK_TYPE(ssize_t, signed)

case $ac_cv_sizeof_int_p in
     *1)
     BITS=8
     ;;
     *2)
     BITS=16
     ;;
     *4)
     BITS=32
     # RCFLAGS used on Windows only at the moment
     RCFLAGS="--target=pe-i386"
     ;;
     *8)
     BITS=64
     # RCFLAGS used on Windows only at the moment
     RCFLAGS="--target=pe-x86-64"
     ;;
esac

OBJ=o
CFUNCTARGET="cfun"
CFDYN="-fPIC $MUSLFLG "
LDDYN="-shared "
SO=so
DASHX=
# OS specific flags go here
case $unicon_host in
     *linux*)
      LDFLAGS="$LDFLAGS -rdynamic "
      LDDYN="$LDDYN $ARCHFLAG "
      CFDYN="$CFDYN $ARCHFLAG "
      RLINK="-rdynamic -Wl,-E "
      RLIBS="-ldl "
        ;;
     *solaris*)
	;;
     *aix*)
       ;;
     *haiku*)
      # ELF, same requirement as Linux and FreeBSD: iconx must export rt
      # symbols so a dlopen'd libcfunc.so can bind cnv_* and the rest.
      LDFLAGS="$LDFLAGS -rdynamic "
      RLINK="-rdynamic -Wl,-E "
        ;;
     *bsd*)
      # Like Linux: iconx must export rt symbols so dlopen'd libcfunc.so can bind cnv_* etc.
      LDFLAGS="$LDFLAGS -rdynamic "
      RLINK="-rdynamic -Wl,-E "
        ;;
     *macos*)
       LDDYN="-Xlinker -undefined -Xlinker dynamic_lookup -shared "
       RLIBS="-ldl "
       DASHX="-x"
	;;
     *windows*)
       EXE=".exe"
       NT="NT"
       DNT="-DNT"
       SO=dll
       DASHG="-G"
       LDFLAGS="$LDFLAGS --static -mnop-fun-dllimport -mwin32 -DPTW32_STATIC_LIB "
       CPPFLAGS="$CPPFLAGS --static -mnop-fun-dllimport -mwin32 -DPTW32_STATIC_LIB "
       # crypt32 and bcrypt are required when statically linking OpenSSL
       # (and thus libssh): bcrypt supplies BCryptGenRandom.
       LIBS="$LIBS -lgdi32 -lws2_32 -liphlpapi -lcrypt32 -lbcrypt"

       WSTKLDFLAG="-Xlinker --stack -Xlinker 8192000"
       WGLIBS="-lopengl32 -lkernel32 -luser32 -lgdi32 -lcomdlg32 -lwinmm"
       WSUBSYS="-Wl,--subsystem,console"
       NTCONDEP="NTCON"
       LIBWUCONSOLE="libwuconsole.a"
       WICONXTARGET="$UNICONWX"
       WICONTTARGET="$UNICONWT"
       WUNICONTARGET="wunicon"
       CFUNCTARGET="windows"
       EXEICONTARGET=icon.$OBJ

       ICONXEXE=$UNICONX.exe
       WICONXEXE=$UNICONWX.exe
       ICONTEXE=$UNICONT.exe
       WICONTEXE=$UNICONWT.exe
       UNICONEXE=unicon.exe
       WUNICONEXE=wunicon.exe
       ICONCEXE=$UNICONC.exe
        ;;
esac

dnl
dnl With a dlltool that makes delay-import libraries, iconx loads
dnl opengl32.dll at the first call of an OpenGL function: loading it takes
dnl most of the time a program needs to start.  The makefile of the runtime
dnl library keeps to -lopengl32 when DLLTOOL is empty.
dnl
if test "x$NT" = "xNT" && test "x$ARCHBITS" = "x64"; then
  AC_CHECK_TOOL([DLLTOOL], [dlltool])
  AC_CHECK_TOOL([NM], [nm], [nm])
  AC_CACHE_CHECK([for delay-loaded DLLs], [ac_cv_delayload], [
    ac_cv_delayload=no
    printf 'EXPORTS\nglFinish\n' > conftest.def
    if test -n "$DLLTOOL" &&
       $DLLTOOL -d conftest.def -D opengl32.dll -y libconftest.a 2>/dev/null; then
      ac_save_LIBS=$LIBS
      LIBS="libconftest.a $LIBS"
      AC_LINK_IFELSE([AC_LANG_PROGRAM([[
#include <windows.h>
#include <GL/gl.h>
]], [[glFinish();]])], [ac_cv_delayload=yes])
      LIBS=$ac_save_LIBS
    fi
    rm -f conftest.def libconftest.a])
  if test "x$ac_cv_delayload" != "xyes"; then
    DLLTOOL=
  fi
else
  DLLTOOL=
fi

if test x"$asan" = x"yes" ; then
  CFDYN="$CFDYN -fsanitize=address"
  LDDYN="$LDDYN -fsanitize=address"
fi
if test x"$tsan" = x"yes" ; then
  CFDYN="$CFDYN -fsanitize=thread"
  LDDYN="$LDDYN -fsanitize=thread"
fi
if test x"$msan" = x"yes" ; then
  CFDYN="$CFDYN -fsanitize=memory"
  LDDYN="$LDDYN -fsanitize=memory"
fi
if test x"$hwasan" = x"yes" ; then
  CFDYN="$CFDYN -fsanitize=hwaddress"
  LDDYN="$LDDYN -fsanitize=hwaddress"
fi
if test x"$ubsan" = x"yes" ; then
  CFDYN="$CFDYN -fsanitize=undefined"
  LDDYN="$LDDYN -fsanitize=undefined"
fi

if test "x$iconc" = "xyes" || test "x$iconc" = "xon" ; then
       ICONCTARGET=Iconc
fi

if test "x$orig_cflags" != "x" -a "x$cross_cflags" = "x" ; then
  CFLAGS="$CFLAGS $orig_cflags"
fi

if test "x$orig_cxxflags" != "x" ; then
  CXXFLAGS="$CXXFLAGS $orig_cxxflags"
fi

dnl Profile-guided optimization of iconx (--enable-pgo).  The flags are kept
dnl out of CFLAGS: the "pgo" target of the top-level Makefile hands them to
dnl src/runtime, first to build an instrumented iconx and, after the test
dnl suite has run as training, to rebuild iconx with the profile.  The
dnl counters are updated atomically because the runtime system is threaded.
dnl This is the gcc flow; clang needs llvm-profdata to merge its raw
dnl profiles, so it is refused rather than left to build something else.
PGO=
PGO_GEN_CFLAGS=
PGO_USE_CFLAGS=
if test x"$pgo" = x"yes" ; then
  if test x"$cross_compiling" = x"yes" ; then
    AC_MSG_ERROR([--enable-pgo runs the test suite with the iconx it builds, so it cannot be used when cross-compiling])
  fi
  AC_MSG_CHECKING([[whether $CC is gcc and not clang]])
  AC_COMPILE_IFELSE(
	[AC_LANG_PROGRAM([[
#if !defined(__GNUC__) || defined(__clang__)
#error not gcc
#endif
	]], [[]])],
	[AC_MSG_RESULT([yes])],
	[
		AC_MSG_RESULT([no])
		AC_MSG_ERROR([--enable-pgo requires gcc; $CC is not gcc (profile-guided optimization with clang is not supported yet)])
	])
  AC_CFLAG([-Werror -fprofile-generate -fprofile-update=atomic],
	[AC_MSG_ERROR([--enable-pgo requires -fprofile-generate -fprofile-update=atomic, which $CC does not support])],
	[PGO_GEN_CFLAGS="-fprofile-generate -fprofile-update=atomic"])
  AC_CFLAG([-Werror -fprofile-use -fprofile-correction -Wno-missing-profile],
	[AC_MSG_ERROR([--enable-pgo requires -fprofile-use -fprofile-correction, which $CC does not support])],
	[PGO_USE_CFLAGS="-fprofile-use -fprofile-correction -Wno-missing-profile"])
  PGO=pgo
fi
AC_SUBST([PGO])
AC_SUBST([PGO_GEN_CFLAGS])
AC_SUBST([PGO_USE_CFLAGS])

dnl When concurrency is enabled, use C11 atomics (<stdatomic.h>) for the
dnl runtime's lock-free flags and counters if the compiler provides them;
dnl otherwise the runtime keeps using its mutexes.  Linked rather than only
dnl compiled, since some targets need libatomic.  Run after CFLAGS are
dnl finalized so e.g. -std=c11 is visible to the probe.
if test "x$concurrency" != "xno"; then
  AC_CACHE_CHECK([for C11 atomics],
    [ac_cv_c11_atomics],
    [AC_LINK_IFELSE(
      [AC_LANG_SOURCE([[
#include <stdatomic.h>
static atomic_int ua_i;
static atomic_intptr_t ua_w;
int main(void) {
   atomic_fetch_add_explicit(&ua_w, 1, memory_order_relaxed);
   atomic_store_explicit(&ua_i, 1, memory_order_release);
   atomic_thread_fence(memory_order_acquire);
   return atomic_load_explicit(&ua_i, memory_order_relaxed) - 1;
}
]])],
      [ac_cv_c11_atomics=yes],
      [ac_cv_c11_atomics=no])])
  if test "x$ac_cv_c11_atomics" = "xyes"; then
    AC_DEFINE([HAVE_C11_ATOMICS], [1],
      [Define if the compiler provides C11 <stdatomic.h> atomics])
  fi
  dnl Atomic operations on plain (non-_Atomic) words, for counters kept in
  dnl fields shared with other data, such as a record's serial number.
  AC_CACHE_CHECK([for atomic builtins on plain words],
    [ac_cv_atomic_builtins],
    [AC_LINK_IFELSE(
      [AC_LANG_SOURCE([[
static long ub_w;
int main(void) {
   return (int)__atomic_fetch_add(&ub_w, 1, __ATOMIC_RELAXED);
}
]])],
      [ac_cv_atomic_builtins=yes],
      [ac_cv_atomic_builtins=no])])
  if test "x$ac_cv_atomic_builtins" = "xyes"; then
    AC_DEFINE([HAVE_ATOMIC_BUILTINS], [1],
      [Define if the compiler provides __atomic builtins on plain words])
  fi

  dnl Thread-local variables, to find the current thread's state without
  dnl calling pthread_getspecific().  Only worth it where reading one is an
  dnl ordinary load: with emulated TLS (MinGW GCC), Darwin's TLV thunk or
  dnl __tls_get_addr() every access is a call, no cheaper than
  dnl pthread_getspecific(), so look for those in the linked program.
  AC_CHECK_TOOL([NM], [nm], [nm])
  AC_CACHE_CHECK([for thread-local variables read in line],
    [ac_cv_tls],
    [AC_LINK_IFELSE(
      [AC_LANG_SOURCE([[
__thread int tls_x;
int main(int argc, char **argv) {
   (void)argv;
   tls_x = argc;
   return tls_x == 0;
}
]])],
      [if $NM conftest$ac_exeext 2>/dev/null |
          grep -E 'emutls|tls_get_addr|tlv_bootstrap' >/dev/null; then
         ac_cv_tls="no, accessed through a call"
       else
         ac_cv_tls=yes
       fi],
      [ac_cv_tls=no])])
  if test "x$ac_cv_tls" = "xyes"; then
    AC_DEFINE([HAVE_TLS], [1],
      [Define if __thread variables are read without a function call])
  fi
fi

dnl Overflow-checked integer arithmetic, for the arithmetic operators.
AC_CACHE_CHECK([for __builtin_add_overflow],
  [ac_cv_builtin_overflow],
  [AC_LINK_IFELSE(
    [AC_LANG_SOURCE([[
int main(void) {
   long a = 1, b = 2, r;
   return __builtin_add_overflow(a, b, &r) | __builtin_sub_overflow(a, b, &r) |
          __builtin_mul_overflow(a, b, &r);
}
]])],
    [ac_cv_builtin_overflow=yes],
    [ac_cv_builtin_overflow=no])])
if test "x$ac_cv_builtin_overflow" = "xyes"; then
  AC_DEFINE([HAVE_BUILTIN_OVERFLOW], [1],
    [Define if the compiler provides __builtin_add_overflow and relatives])
fi

if test x"$debug" = x"yes" ; then
  STRIP="@\#strip"
else
  STRIP="strip $DASHX"
fi

AC_SUBST(UNICONX)
AC_SUBST(UNICONT)
AC_SUBST(UNICONWX)
AC_SUBST(UNICONWT)
AC_SUBST(UNICONC)

AC_SUBST(EXE)
AC_SUBST(WSTKLDFLAG)
AC_SUBST(WGLIBS)
AC_SUBST(DLLTOOL)
AC_SUBST(WSUBSYS)
AC_SUBST(NT)
AC_SUBST(DNT)
AC_SUBST(NTCONDEP)
AC_SUBST(LIBWUCONSOLE)
AC_SUBST(WICONXTARGET)
AC_SUBST(WICONTTARGET)
AC_SUBST(WUNICONTARGET)
AC_SUBST(CFUNCTARGET)
AC_SUBST(EXEICONTARGET)
AC_SUBST(RCFLAGS)
AC_SUBST(ICONXEXE)
AC_SUBST(WICONXEXE)
AC_SUBST(ICONTEXE)
AC_SUBST(WICONTEXE)
AC_SUBST(UNICONEXE)
AC_SUBST(WUNICONEXE)
AC_SUBST(ICONCEXE)

AC_SUBST(OBJ)
AC_SUBST(BITS)
AC_SUBST(unicon_os)
AC_SUBST(unicon_osdist)
AC_SUBST(unicon_osrel)
AC_SUBST(unicon_cpu)
AC_SUBST(unicon_host)

AC_SUBST(CC)
AC_SUBST(RLINK)
AC_SUBST(RLIBS)
AC_SUBST(CFDYN)
AC_SUBST(LDDYN)
AC_SUBST(SO)
AC_SUBST(ICONCTARGET)
AC_SUBST(ICONCCFLAGS)

AC_SUBST(UDBTOOLS)
AC_SUBST(UNIPROGS)

if test "x$doc" = "xyes"; then
   UDOC=doc
fi

if test "x$htmldoc" = "xyes"; then
   HTMLDOC=htmldoc
fi

AC_SUBST(UDOC)
AC_SUBST(HTMLDOC)

# Do we have rdynamic?
#AC_LANG_PUSH(C)
#ac_ld_flag_save="$LDFLAGS"
#LDFLAGS="$LDFLAGS -rdynamic"
#AC_MSG_CHECKING([[whether linker supports -rdynamic]])
#AC_LINK_IFELSE(
#	[AC_LANG_PROGRAM([[]])],
#	[AC_MSG_RESULT([yes])],
#	[
#		LDFLAGS="$ac_ld_flag_save"
#		AC_MSG_RESULT([no])
#	])
#AC_LANG_POP(C)


if test "x$thin" = "xyes"; then

   if test "x$graphics" = "xon"; then
      graphics=no
   fi

   if test "x$graphics3d" = "xon"; then
      graphics3d=no
   fi

   if test "x$concurrency" = "xon"; then
      concurrency=no
   fi

   if test "x$pattern" = "xon"; then
      pattern=no
   fi

   if test "x$audio" = "xon"; then
      audio=no
   fi

   if test "x$database" = "xon"; then
      database=no
   fi

   if test "x$voip" = "xon"; then
      voip=no
   fi

   if test "x$plugins" = "xon"; then
      plugins=no
   fi

   if test "x$ssl" = "xon"; then
      ssl=no
   fi

   if test "x$ssh" = "xon"; then
      ssh=no
   fi

   if test "x$ffi" = "xon"; then
      ffi=no
   fi

   if test "x$multiprograms" = "xon" && test "x$concurrency" = "xno"; then
      multiprograms=no
   fi
  # what else we need to disable?
fi

AC_CHECK_FUNCS([socket bcopy bzero memcpy memset inet_aton inet_pton \
	       snprintf vsprintf rename ftruncate flock fsync \
	       getrlimit setrlimit strerror vfork \
	       getrusage sysconf profil getenv_r clock_gettime \
          ctime_r asctime_r gmtime_r localtime_r \
          gethostname getuid getpwuid])

AC_FUNC_STRERROR_R()

AC_REPLACE_FUNCS(getopt)
AC_FUNC_FORK()
AC_CHECK_LIB(dbm,main)
AC_CHECK_LIB(ndbm,main)

# Probes needed by the vendored GDBM in src/gdbm; its autoconf.h maps
# these (and the generic checks above) onto the names GDBM expects.
AC_CHECK_SIZEOF(off_t)
AC_FUNC_MMAP
# Last test that runs a program. Instrument the build itself from here on.
CFLAGS="$CFLAGS $san_cflags"
CXXFLAGS="$CXXFLAGS $san_cxxflags"
LDFLAGS="$LDFLAGS $san_ldflags"
AC_CHECK_FUNCS([msync lockf __freadahead])
AC_CHECK_MEMBERS([struct stat.st_blksize])

# we don't need sqlite to be added to $LIBS, not yet at least
saved_libs="$LIBS"
AC_CHECK_HEADERS([sqlite3.h])
AC_CHECK_LIB(sqlite3, sqlite3_config)
LIBS="$saved_libs"

if test "x$ac_cv_header_sqlite3_h" = "xyes" -a  "x$ac_cv_lib_sqlite3_sqlite3_config" = "xyes"; then
  SQLITE="sqlite"
else
  SQLITE=""
fi
AC_SUBST(SQLITE)

AC_SEARCH_LIBS([getaddrinfo],[socket],
	[AC_DEFINE([HAVE_GETADDRINFO], [1], [getaddinfo])])

AC_SEARCH_LIBS([crypt],[crypt],
	[AC_DEFINE([HAVE_CRYPT], [1], [crypt])])

# Android's C library declares glob() only from API level 28; Termux
# provides it in libandroid-glob.
AC_SEARCH_LIBS([glob],[android-glob],[],
  [case $host_os in
     *android*) AC_MSG_ERROR([glob() not found: install libandroid-glob]) ;;
   esac])
# Android's headers declare some functions only from a later API level
# than the one the build targets, while its C library may still export
# them, so these must be declared by their header as well as link.
m4_define([UNI_CHECK_DECLARED_FUNC],
[AC_CACHE_CHECK([for $2 in <$1>], [uni_cv_func_$2],
   [AC_LINK_IFELSE([AC_LANG_PROGRAM([[#include <$1>]], [[(void) $2;]])],
      [uni_cv_func_$2=yes], [uni_cv_func_$2=no])])
 AS_IF([test "x$uni_cv_func_$2" = xyes],
   [AC_DEFINE(AS_TR_CPP([HAVE_$2]), [1], [Define to 1 if <$1> declares $2.])])
])
m4_define([UNI_CHECK_DECLARED_FUNCS],
  [m4_foreach_w([uni_fn], [$2], [UNI_CHECK_DECLARED_FUNC([$1], uni_fn)])])
UNI_CHECK_DECLARED_FUNCS([pwd.h], [getpwent setpwent])
UNI_CHECK_DECLARED_FUNCS([grp.h], [getgrent setgrent])
UNI_CHECK_DECLARED_FUNCS([netdb.h], [sethostent])
UNI_CHECK_DECLARED_FUNCS([unistd.h], [getdomainname])

if test "x$multiprograms" = "xno"; then
  # The interpreter keeps a thread's state as part of a program's.
  if test "x$concurrency" != "xno"; then
    AC_MSG_ERROR([--disable-multiprograms requires --disable-concurrency])
  fi
  AC_DEFINE([NoMultiProgram], [1], [No MultiProgram])
fi

# The compiler's threads follow the interpreter. With no interpreter
# threads, iconc cannot have them either. With interpreter threads,
# iconc has them unless --disable-iconcurrency was given.
if test "x$concurrency" = "xno"; then
  if test "x$coniconc" = "xyes"; then
    AC_MSG_WARN([iconc concurrency requires interpreter concurrency; disabling it])
  fi
  coniconc=no
elif test -z "$coniconc"; then
  coniconc=yes
fi

if test "x$concurrency" = "xno"; then
  AC_DEFINE([NoConcurrent], [1], [No Concurrency])
fi

if test "x$coniconc" != "xyes"; then
  AC_DEFINE([NoConcurrentCOMPILER], [1], [No ConcurrentCOMPILER])
fi

if test "x$pattern" = "xno"; then
  AC_DEFINE([NoPattern], [1], [No PatternType])
fi

if test "x$ovld" = "xyes"; then
  AC_DEFINE([OVLD], [1], [Enable Operator Overloading])
fi

if test "x$inlinegen" = "xyes"; then
  AC_DEFINE([InlineGenerators], [1], [Step to-by and ! inside the interpreter])
fi

if test "x$unicode" = "xyes" || test "x$unicode" = "xon" ; then
  AC_DEFINE([UniconUnicode], [1], [Native Unicode string support])
fi
#AM_CONDITIONAL([GRAPHICS], [test x$graphics = xyes])

CHECK_ZLIB()

# Before any graphics check: the X11 path and the SDL path both use it,
# and only one of them runs.
find_pkg_config()

if ! test "x$graphics" = "xno"; then

  # The SDL3 backend replaces X11 for 2D graphics.  It is the default
  # on macOS when SDL3 is installed.  Elsewhere X11 comes first, and SDL3
  # is used when X11 is not found.  MS Windows keeps its own graphics.
  xlib_checked=no
  if test "x$sdlgraphics" = "xauto" ; then
    if test "x$unicon_os" = "xmacos" ; then
      sdlgraphics=try
    elif test "x$unicon_os" = "xwindows" ; then
      sdlgraphics=no
    else
      CHECK_XLIB()
      xlib_checked=yes
      if test "x$cv_libX11" = "xyes" ; then
        sdlgraphics=no
      else
        AC_MSG_NOTICE([X11 not found; trying SDL3 graphics])
        sdlgraphics=try
      fi
    fi
  fi
  if test "x$sdlgraphics" != "xno" ; then
    CHECK_SDL3()
    if test "x$cv_libSDL3" = "xyes" ; then
      # the canvas draws text with FreeType; find it where SDL3 came from
      if test "x$freetype_HOME" = "x" ; then
        pkg_home([freetype], [freetype2])
      fi
      # MSYS2 headers live in $MSYSTEM_PREFIX/include/freetype2, which
      # the compiler does not search, and pkg-config is often not installed.
      if test "x$freetype_HOME" = "x" ; then
        if test -n "$MSYSTEM_PREFIX" ; then
          if test -f "$MSYSTEM_PREFIX/include/freetype2/freetype/freetype.h" ; then
            freetype_HOME=$MSYSTEM_PREFIX
          fi
        fi
      fi
      CHECK_FREETYPE()
      # --without-freetype skips the check above. Do not enable FreeType
      # again through the static closure or the DLL import library.
      if test "x$with_freetype" != "xno" ; then
      if test "x$graphics_libs" = "xauto" ; then
        if test "ms$unicon_os" = "mswindows" ; then
          graphics_libs=static
        else
          graphics_libs=shared
        fi
      fi
      if test "x$graphics_libs" != "xstatic" -a "x$graphics_libs" != "xshared" ; then
        AC_MSG_ERROR([--with-graphics-libs must be static or shared])
      fi
      if test "x$graphics_libs" = "xstatic" -a "ms$unicon_os" != "mswindows" ; then
        AC_MSG_ERROR([--with-graphics-libs=static is only supported on Windows])
      fi
      # Static: one executable. pkg-config lists the libraries FreeType and
      # SDL were built against (harfbuzz, brotli, bzip2, and the Windows
      # system libraries). A probe of one symbol is not enough, because
      # --static selects libfreetype.a and only some of its objects refer
      # to those libraries.
      # Shared: the DLL import libraries. --static would otherwise skip
      # them unless they are named outright.
      if test "x$graphics_libs" = "xstatic" ; then
        if test -z "$PKG_CONFIG" || \
           ! $PKG_CONFIG --exists sdl3 || ! $PKG_CONFIG --exists freetype2 ; then
          AC_MSG_ERROR([static SDL graphics needs pkg-config modules sdl3 and freetype2 (or pass --with-graphics-libs=shared)])
        fi
        sdl_static_cflags=`$PKG_CONFIG --static --cflags sdl3`
        # -mwindows would take the console from iconx
        sdl_static_libs=`$PKG_CONFIG --static --libs sdl3 | sed 's/-mwindows//g'`
        STATIC_FREETYPE()
        ft_cpp=$CPPFLAGS
        ft_libs=$LIBS
        LIBS=`echo " $LIBS " | sed \
          -e 's/ -l:libSDL3.dll.a / /g' \
          -e 's/ -lSDL3 / /g' \
          -e 's/ -l:libfreetype.dll.a / /g' \
          -e 's/ -lfreetype / /g' \
          -e 's/^ *//' -e 's/ *$//'`
        LIBS="$ft_static_libs $sdl_static_libs $LIBS"
        # Graphite, reached through FreeType's HarfBuzz, is C++. This SDL
        # static link is what needs the C++ runtime. Windows already passes
        # --static, so -lstdc++ is libstdc++.a and adds no DLL.
        case " $LIBS " in
        *" -lstdc++ "*) ;;
        *) LIBS="$LIBS -lstdc++" ;;
        esac
        CPPFLAGS="$CPPFLAGS $ft_static_cflags $sdl_static_cflags"
        FREETYPE_CFLAGS="$ft_static_cflags"
        AC_MSG_CHECKING([for static SDL3 and FreeType])
        AC_LINK_IFELSE([AC_LANG_PROGRAM([[
#include <SDL3/SDL.h>
#include <ft2build.h>
#include FT_FREETYPE_H
]], [[return SDL_Init(0) + FT_Open_Face(0, 0, 0, 0);]])],
          [cv_libSDL3=yes
           cv_libfreetype=yes
           AC_MSG_RESULT([yes])
           AC_DEFINE([HAVE_LIBFREETYPE], [1], [Define to 1 if you have lib freetype])],
          [AC_MSG_ERROR([static SDL3/FreeType link failed; pass --with-graphics-libs=shared to use the DLLs])])
      else
      # Shared libraries. On Windows, --static skips a DLL import library
      # unless it is named outright.
      if test "ms$unicon_os" = "mswindows" ; then
        case " $LIBS " in
        *" -lSDL3 "*)
          LIBS=`echo " $LIBS " | sed 's/ -lSDL3 / -l:libSDL3.dll.a /g;s/^ *//;s/ *$//'`
          ;;
        esac
      fi
      if test "x$cv_libfreetype" = "xyes" -a "ms$unicon_os" = "mswindows" ; then
        case " $LIBS " in
        *" -lfreetype "*)
          ft_libs=$LIBS
          LIBS=`echo " $LIBS " | sed 's/ -lfreetype / -l:libfreetype.dll.a /g;s/^ *//;s/ *$//'`
          AC_MSG_CHECKING([for FreeType through its import library])
          AC_LINK_IFELSE([AC_LANG_PROGRAM([[
#include <ft2build.h>
#include FT_FREETYPE_H
]], [[return FT_Open_Face(0, 0, 0, 0);]])],
            [AC_MSG_RESULT([yes])],
            [AC_MSG_RESULT([no])
             LIBS=$ft_libs])
          ;;
        esac
      fi
      # If the probe missed FreeType entirely, try the import library alone.
      if test "x$cv_libfreetype" != "xyes" -a "ms$unicon_os" = "mswindows" ; then
        ft_cpp=$CPPFLAGS
        ft_ld=$LDFLAGS
        ft_libs=$LIBS
        ft_cflags=
        ft_lflags=
        if test "x$freetype_HOME" != "x" ; then
          ft_cflags="-I${freetype_HOME}/include/freetype2"
          ft_lflags="-L${freetype_HOME}/lib"
        elif test -n "$MSYSTEM_PREFIX" ; then
          ft_cflags="-I${MSYSTEM_PREFIX}/include/freetype2"
          ft_lflags="-L${MSYSTEM_PREFIX}/lib"
        fi
        CPPFLAGS="$CPPFLAGS $ft_cflags"
        LDFLAGS="$LDFLAGS $ft_lflags"
        LIBS="-l:libfreetype.dll.a $LIBS"
        AC_MSG_CHECKING([for FreeType through its import library])
        AC_LINK_IFELSE([AC_LANG_PROGRAM([[
#include <ft2build.h>
#include FT_FREETYPE_H
]], [[return FT_Open_Face(0, 0, 0, 0);]])],
          [cv_libfreetype=yes
           FREETYPE_CFLAGS="$ft_cflags"
           AC_MSG_RESULT([yes])
           AC_DEFINE([HAVE_LIBFREETYPE], [1], [Define to 1 if you have lib freetype])],
          [AC_MSG_RESULT([no])
           CPPFLAGS=$ft_cpp
           LDFLAGS=$ft_ld
           LIBS=$ft_libs])
      fi
      fi
      fi
      if test "x$cv_libfreetype" = "xyes" ; then
        sdlgraphics=yes
      elif test "x$sdlgraphics" = "xyes" ; then
        AC_MSG_ERROR([SDL graphics requires FreeType (libfreetype-dev or equivalent)])
      else
        sdlgraphics=no
      fi
    elif test "x$sdlgraphics" = "xyes" ; then
      AC_MSG_ERROR([SDL graphics requires SDL3 (libsdl3-dev or equivalent)])
    else
      sdlgraphics=no
    fi
  fi

  if test "x$sdlgraphics" = "xyes" ; then
    AC_DEFINE([SDLGraphics], [1], [2D graphics through SDL3])
    CHECK_FONTCONFIG()
  elif test "x$xlib_checked" != "xyes" ; then
    CHECK_XLIB()
  fi

  # if we have X11 or SDL3, or are running on MS Windows, check for graphics libs
  if test "x$cv_libX11" = xyes -o "x$sdlgraphics" = "xyes" -o "ms$unicon_os" = "mswindows" ; then

    if test "x$sdlgraphics" != "xyes" ; then
      CHECK_FREETYPE()
      # 3D text on MS Windows draws with FreeType. Link all of it here too.
      if test "x$cv_libfreetype" = "xyes" -a "ms$unicon_os" = "mswindows" ; then
        LINK_FREETYPE_WINDOWS()
      fi
    fi
    if test "x$graphics3d" != "xno" ; then
      CHECK_HARFBUZZ()
    fi
    # iconc must pass -I.../freetype2 so gcc finds ft2build.h from rt.h
    if test "x$cv_libfreetype" = "xyes" ; then
      AC_DEFINE_UNQUOTED([ICONC_FREETYPE_CPPFLAGS], ["$FREETYPE_CFLAGS"],
        [Extra cpp flags for iconc when compiling user C (ft2build.h).])
    fi
    if test "x$sdlgraphics" != "xyes" ; then
      CHECK_XFT()
    fi
    CHECK_JPEG()
    CHECK_PNG()

    if ! test "x$graphics3d" = "xno"; then
       # assume we have opengl on windows
       if test "ms$unicon_os" = "mswindows" ; then
          cv_libGL=yes
	  cv_opengl=yes
	  AC_DEFINE([HAVE_LIBGL], [1])
       elif test "x$sdlgraphics" = "xyes" -a "x$unicon_os" = "xmacos" ; then
          # SDL graphics on macOS: 3D through the OpenGL framework
          AC_CHECK_HEADERS([OpenGL/gl.h],
                           [cv_opengl=yes], [cv_opengl=no; break])
          if test "x$cv_opengl" = "xyes" ; then
             cv_libGL=yes
             AC_DEFINE([HAVE_LIBGL], [1])
             LIBS="$LIBS -framework OpenGL"
             # Apple deprecated OpenGL; it still works
             CFLAGS="$CFLAGS -DGL_SILENCE_DEPRECATION"
          fi
       else
          CHECK_OPENGL()
       fi
    else
      AC_DEFINE([NoGraphics3D], [1], [No Graphics3D])
    fi

    # MIDI through PlayAudio uses AudioToolbox. --disable-audio skips it.
    if test "x$sdlgraphics" = "xyes" -a "x$unicon_os" = "xmacos" \
         -a ! "x$audio" = "xno"; then
       LIBS="$LIBS -framework AudioToolbox -framework CoreFoundation"
    fi

    echo "Building with graphics..."
    GRAPHICS=graphics

    if test "ms$unicon_os" != "mswindows" -a "x$sdlgraphics" != "xyes" ; then
       CHECK_XPM()
       XL="\$(XLIBS)"
    fi

#    Any system specific graphics related config can go here
    case $unicon_host in
     *linux*)
        ;;
     *solaris*)
        XLIBS="-L/usr/X11R6/lib/64 -R/usr/X11R6/lib/64 -lX11"
        ;;
     *aix*)
        ;;
     *bsd*)
        ;;
     *macos*)
        if test "x$sdlgraphics" != "xyes" ; then
          XLIBS="-L/opt/X11/lib -L/usr/X11R6/lib -L/usr/local/lib -lX11"
        fi
	;;
     *windows*)
        ;;
    esac

  else
    echo "Graphics library missing: building without graphics..."
  fi

else
  echo "Building without graphics..."
  graphics3d=no
  AC_DEFINE([NoGraphics], [1], [No Graphics])
  AC_DEFINE([NoGraphics3D], [1], [No Graphics3D])
fi

  AC_SUBST(XLIBS)
  AC_SUBST(GRAPHICS)
  AC_SUBST(XL)
  AC_SUBST(CMNT)
  AC_SUBST(SLNT)
  AC_SUBST(DASHS)
  AC_SUBST(DASHG)
  AC_SUBST(STRIP)

# Co-expression switch: path relative to TOPDIR (see Makedefs.in RSWITCH_SRC).  We do not copy
# into src/common/rswitch.[csS]; leftover files from older configure runs are removed by
# distclean/Pure in the top Makefile.
# Android executables are position-independent, and the 32-bit native
# switches load absolute addresses.
case $host_os-$ARCHBITS in
    *android*-32) native_coswitch=no ;;
esac
if test "x$native_coswitch" = "xno"; then
    echo "Native coswitch disabled, build will use pthreadcoswitch.c"
    AC_DEFINE([NoNativeCoswitch], [1], [No Native Coswitch])
    RSWITCH_REL=src/common/pthreadcoswitch.c
elif test -f "$srcdir/src/asm/$unicon_host-rswitch.s"; then
    echo "Native coswitch (assembler) available for $unicon_host"
    RSWITCH_REL=src/asm/$unicon_host-rswitch.s
elif test -f "$srcdir/src/asm/$unicon_host-rswitch.c"; then
    echo "Native coswitch (C) available for $unicon_host"
    RSWITCH_REL=src/asm/$unicon_host-rswitch.c
else
    echo "No native coswitch for $unicon_host; build will use pthreadcoswitch.c"
    AC_DEFINE([NoNativeCoswitch], [1], [No Native Coswitch])
    RSWITCH_REL=src/common/pthreadcoswitch.c
fi
AC_SUBST([RSWITCH_REL])
if test "x$RSWITCH_REL" = "xsrc/common/pthreadcoswitch.c" && test "x$concurrency" = "xno"; then
  AC_MSG_ERROR([pthread-based co-expression switching requires concurrency])
fi

if ! test "x$plugins" = "xno"; then
  AC_SEARCH_LIBS([dlopen], [dl dld],
        [AC_DEFINE([HAVE_LIBDL], [1], [define to 1 if you have dlopen])],
	[])

  if test "x$ac_cv_search_dlopen" != "xno" ; then
    PLUGINS=upexample
    AC_CHECK_LIB(lxc,lxc_get_version,[PLUGINS="$PLUGINS lxcunicon"])
  else
    PLUGINS=
  fi
else
  AC_DEFINE([NoLoadFunc], [1], [No LoadFunc])
  CFUNCTARGET="disabled"
  PLUGINS=
fi
AC_SUBST([PLUGINS])

# libunicon: a separately compiled, position-independent copy of the
# interpreter's run-time system, linked as a shared library and kept
# as a static one, libunicon.a.  Host threads become threads of the
# program, so it needs concurrency.
LIBUNICON=
LIBUNICON_CFLAGS=
LIBUNICON_LIBS=
if test "x$libunicon" = "xyes" || test "x$libunicon" = "xon"; then
  if test "x$concurrency" = "xno"; then
    AC_MSG_ERROR([--enable-libunicon requires concurrency])
  fi
  case $host_os in
     *android*)
       # An app loads its library with dlopen(), and Android's linker
       # refuses a library that has static thread-local storage there,
       # so the thread-local variables keep the default, dynamic model.
       # Threads are in its C library.
       LIBUNICON=libunicon
       LIBUNICON_CFLAGS="-fPIC"
       ;;
     *linux*|*bsd*)
       LIBUNICON=libunicon
       LIBUNICON_CFLAGS="-fPIC -ftls-model=initial-exec"
       LIBUNICON_LIBS="-lpthread"
       ;;
     *)
       AC_MSG_ERROR([--enable-libunicon is not available on $unicon_host])
       ;;
  esac
fi
AC_SUBST([LIBUNICON])
AC_SUBST([LIBUNICON_CFLAGS])
AC_SUBST([LIBUNICON_LIBS])

# A cross build makes libunicon alone, with the tools of a native build.
NATIVE_UNICON=
if test "x$native_unicon" != "x" -a "x$native_unicon" != "xno"; then
  if test "x$LIBUNICON" = "x"; then
    AC_MSG_ERROR([--with-native-unicon builds libunicon alone: add --enable-libunicon])
  fi
  if test ! -x "$native_unicon/bin/urtt"; then
    AC_MSG_ERROR([--with-native-unicon: no urtt in $native_unicon/bin])
  fi
  # urtt and the sources of the run-time system go together
  native_version=`sed -n 's/^@%:@define PACKAGE_VERSION "\(.*\)"/\1/p' "$native_unicon/src/h/auto.h"`
  if test "x$native_version" != "x$PACKAGE_VERSION"; then
    AC_MSG_ERROR([--with-native-unicon: the Unicon in $native_unicon is version $native_version, and this one is $PACKAGE_VERSION])
  fi
  # urtt writes C, and unicon icode, for the word size of its own build, and
  # the icode of a real number differs between 32-bit systems
  native_ptr=`sed -n 's/^@%:@define SIZEOF_INT_P //p' "$native_unicon/src/h/auto.h"`
  if test "x$native_ptr" != "x8" -o "x$ac_cv_sizeof_int_p" != "x8"; then
    AC_MSG_ERROR([--with-native-unicon: both the host and the Unicon in $native_unicon have to be 64-bit])
  fi
  # nor can the library load icode with another byte order or string layout
  if test "x$ac_cv_c_bigendian" = "xyes"; then
    AC_MSG_ERROR([--with-native-unicon: the host has to be little-endian])
  fi
  native_unicode=no
  if grep '^@%:@define UniconUnicode 1' "$native_unicon/src/h/auto.h" >/dev/null; then
    native_unicode=yes
  fi
  host_unicode=no
  if test "x$unicode" = "xyes" -o "x$unicode" = "xon"; then
    host_unicode=yes
  fi
  if test "x$native_unicode" != "x$host_unicode"; then
    AC_MSG_ERROR([--with-native-unicon: give both builds --enable-unicode, or neither])
  fi
  NATIVE_UNICON=`cd "$native_unicon" && pwd`
fi
AC_SUBST([NATIVE_UNICON])
#AC_CHECK_FUNC(dlopen,
#	[AC_DEFINE([HAVE_DLOPEN], [1], [dlopen for shared object via c functions])])

if ! test "x$audio" = "xno"; then
   CHECK_SDL()
   CHECK_SMPEG()
   CHECK_OPENAL()
   # SDL3 is a player of its own, not a piece of the SDL graphics backend.
   # X11 and Windows graphics use it too. The graphics section already
   # looked when it was choosing a backend.
   if test "x$cv_libSDL3" != "xyes"; then
      CHECK_SDL3()
   fi
   # The decoders are of use only to a player.
   if test "x$cv_libopenal" = "xyes" -o "x$cv_libSDL3" = "xyes"; then
      CHECK_OGG()
      CHECK_OPUS()
   fi
   if test "x$cv_libSDL3" = "xyes" -a "x$unicon_os" = "xmacos" \
        -a "x$sdlgraphics" != "xyes"; then
      LIBS="$LIBS -framework AudioToolbox -framework CoreFoundation"
   fi
   # The audio mixer uses the OSS API, which only Linux provides as
   # linux/soundcard.h; elsewhere the mixer is a stub.
   AC_CHECK_HEADERS([linux/soundcard.h])
else
  AC_DEFINE([NoAudio], [1], [No Audio])
fi

if ! test "x$voip" = "xno"; then
    # A C++ compiler must be present and usable
    if test "$GXX" = "yes"; then
      CHECK_VOICE()
    else
         echo "VOIP: missing or untrusted C++; CXX is $CXX and GXX is $GXX"
    fi
else
  AC_DEFINE([NoVoip], [1], [No VOIP])
fi

if ! test "x$database" = "xno"; then
   if test "ms$unicon_os" = "mswindows" ; then
     CHECK_ODBC32()
   else
     CHECK_ODBC()
   fi
else
   AC_DEFINE([NoDatabase], [1], [No Database])
fi


CHECK_PTHREAD()

if ! test "x$ssl" = "xno" ; then
   CHECK_OPENSSL()
else
   AC_DEFINE([NoDatabase], [1], [No Database])
fi

if ! test "x$ssh" = "xno" ; then
   CHECK_LIBSSH()
fi

if ! test "x$ffi" = "xno" ; then
   CHECK_LIBFFI()
fi

# autoconf does this too late, so just do it now...
test "x$prefix" = xNONE && prefix=$ac_default_prefix
test "x$exec_prefix" = xNONE && exec_prefix='${prefix}'


if test x"$werror" = x"yes" ; then
  AC_CFLAG([-Werror])
  AC_CXXFLAG([-Werror])
fi


AC_SUBST(JV_LDFLAGS)
AC_SUBST(GL_CFLAGS)
AC_SUBST(GL_LDFLAGS)

AC_SUBST(prefix)
AC_SUBST(exec_prefix)
AC_SUBST(bindir)
AC_SUBST(libdir)
AC_SUBST(docdir)
AC_SUBST(mandir)
AC_SUBST(htmldir)

    cprefix="$prefix"
    cexec_prefix="$exec_prefix"
    cbindir="$bindir"
    clibdir="$libdir"
    cdocdir="$docdir"
    cmandir="$mandir"

for I in 1 2 3 4 5 6 7 8 9 10; do
    eval cprefix="\"$cprefix\""
    eval cexec_prefix="\"$cexec_prefix\""
    eval cbindir="\"$cbindir\""
    eval clibdir="\"$clibdir\""
    eval cdocdir="\"$cdocdir\""
    eval cmandir="\"$cmandir\""

done


AC_DEFINE_UNQUOTED([config_prefix],      ["${cprefix}"], [prefix])
AC_DEFINE_UNQUOTED([config_exec_prefix], ["${cexec_prefix}"], [exec_prefix])
AC_DEFINE_UNQUOTED([config_bindir],      ["${cbindir}"], [bindir])
AC_DEFINE_UNQUOTED([config_libdir],      ["${clibdir}"], [libdir])
AC_DEFINE_UNQUOTED([config_docdir],      ["${cdocdir}"], [docdir])
AC_DEFINE_UNQUOTED([config_man],         ["${cmandir}"], [mandir])

AC_CHECK_GLOBAL(sys_nerr)
AC_CHECK_GLOBAL(sys_errlist)
AC_VAR_TIMEZONE_EXTERNALS()
AC_STRUCT_TIMEZONE()

dnl Plugin shared libraries use -shared; -no-pie (added for musl executables) conflicts with
dnl -shared on Alpine (undefined reference to main from crt1). Expose linker flags without it.
dnl Strip only a standalone -no-pie token (space-delimited), not substrings like -Wl,-no-pie.
PLUGIN_LDFLAGS=`echo " $LDFLAGS " | sed 's/ -no-pie / /g' | sed 's/  */ /g' | sed 's/^ //;s/ $//'`
AC_SUBST([PLUGIN_LDFLAGS])

dnl Escape configure flag values for embedding in C string literals (ccomp_param.h).
dnl Leading space keeps growcat concatenation spacing simple.
iconc_c_escape() {
  printf ' %s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'
}
ICONC_CC_STR=`iconc_c_escape "$CC"`
ICONC_CPPFLAGS_STR=`iconc_c_escape "$CPPFLAGS"`
ICONC_CFLAGS_STR=`iconc_c_escape "$CFLAGS"`
ICONCCFLAGS_STR=`iconc_c_escape "$ICONCCFLAGS"`
ICONC_LDFLAGS_STR=`iconc_c_escape "$LDFLAGS"`
AC_SUBST([ICONC_CC_STR])
AC_SUBST([ICONC_CPPFLAGS_STR])
AC_SUBST([ICONC_CFLAGS_STR])
AC_SUBST([ICONCCFLAGS_STR])
AC_SUBST([ICONC_LDFLAGS_STR])

AC_CONFIG_FILES([Makefile:Makefile.in],)
AC_CONFIG_FILES([Makedefs:Makedefs.in],)
AC_CONFIG_FILES([Makedefs.uni:Makedefs.uni.in],)
AC_CONFIG_HEADERS([src/h/auto.h:src/h/auto.in],)
AC_CONFIG_FILES([src/iconc/ccomp_param.h:src/iconc/ccomp_param.h.in],)

dnl Out-of-tree build: set up the build directory (see the script).
AC_CONFIG_COMMANDS([build-tree], [
if test "x$srcdir" != "x."; then
  $SHELL "$srcdir/config/scripts/buildtree.sh" "$srcdir" || as_fn_error $? "cannot set up the build directory"
fi
])

AC_OUTPUT



if test "x$cv_libz"   = "xyes" ; then
   ctmp=" + Compression        : +ZLIB"
else
   ctmp=" - Compression        : -ZLIB"
fi

# want graphics
if test "x$graphics" = "xyes" || test "x$graphics" = "xon" ; then
  gtmp="Graphics           :"
  if test "x$sdlgraphics" = "xyes" ; then
    if test "x$cv_libfontconfig" = "xyes" ; then
      gtmp=" + $gtmp +SDL3 +fontconfig "
    else
      gtmp=" + $gtmp +SDL3 "
    fi
  elif test "x$cv_libX11"    = "xyes" ; then
    gtmp=" + $gtmp +X11 "
  else
    if test "x$graphics" = "xyes" ; then
        AC_MSG_ERROR("Graphics requires libx11-dev or equivalent")
    fi
    gtmp=" - $gtmp -X11 "
  fi

  if test "x$cv_libjpeg" = "xyes" ; then gtmp="$gtmp +JPG " ; else gtmp="$gtmp -JPG " ; fi


  if test "x$cv_libpng"  = "xyes" ; then gtmp="$gtmp +PNG " ; else gtmp="$gtmp -PNG " ; fi

  if test "x$sdlgraphics" != "xyes" ; then
    if test "x$cv_libXft"   = "xyes" ; then gtmp="$gtmp +XFT " ; else gtmp="$gtmp -XFT " ; fi
  fi
  if test "ms$unicon_os" != "mswindows" -a "x$sdlgraphics" != "xyes" ; then
    if test "x$cv_libXpm" = "xyes" ; then gtmp="$gtmp +XPM " ; else gtmp="$gtmp -XPM " ; fi
  fi
  if test "x$cv_libfreetype"   = "xyes" ; then
    gtmp="$gtmp+Freetype " ; else gtmp="$gtmp-FreeType " ; fi
else
#disabled graphics
  gtmp=" ! Graphics"
fi

# want graphics3d
if test "x$graphics3d" = "xyes" || test "x$graphics3d" = "xon" ; then

  if test "x$cv_libGL"   = "xyes" ; then
    gdtmp="$gdtmp+OpenGL "
    if test "x$cv_libharfbuzz" = "xyes" ; then
      gdtmp="$gdtmp+HarfBuzz " ; else gdtmp="$gdtmp-HarfBuzz " ; fi
  else
    if test "x$graphics3d" = "xyes" ; then
        AC_MSG_ERROR("3D graphics requires libGL-dev")
    fi
    gdtmp="$gdtmp-OpenGL "
  fi

  if test "x$cv_opengl" = "xyes" ; then
    gdtmp=" + Graphics3D         : $gdtmp"
  else
    if test "x$graphics3d" = "xyes" ; then
        AC_MSG_ERROR("3D graphics requires opengl library")
     fi
    gdtmp=" - Graphics3D         : $gdtmp"
  fi
else
#disabled graphics3D
  gdtmp=" ! Graphics3D"
fi

# want concurrency
if test "x$concurrency" = "xyes" || test "x$concurrency" = "xon" ; then
  if test "x$cv_libpthread"  = "xyes" ; then
    contmp=" + Concurrency        : +pthread"
  else
    contmp=" - Concurrency        : -pthread"
  fi
else
  #disabled Concurrency
  contmp=" ! Concurrency"
  if test "x$concurrency" = "xyes" ; then
     AC_MSG_ERROR("concurrency requires libpthread-dev")
  fi
fi

# want audio. --enable-audio needs a player, SDL3 or OpenAL.
if test "x$audio" = "xyes" || test "x$audio" = "xon" ; then
  if test "x$cv_libopenal" = "xyes" ; then
    atmp=" + Audio              : +OpenAL "
  else
    if test "x$audio" = "xyes" && test "x$cv_libSDL3" != "xyes" ; then
       AC_MSG_ERROR("audio requires libsdl3-dev or libopenal-dev")
    fi
    atmp=" - Audio              : -OpenAL "
  fi

  # what it can play besides WAV files
  atmp="$atmp("
  if test "x$cv_libogg" = "xyes" ; then
    atmp="$atmp +ogg " ; else atmp="$atmp -ogg " ; fi
  if test "x$cv_libvorbis" = "xyes" ; then
    atmp="$atmp +vorbis " ; else atmp="$atmp -vorbis " ; fi
  if test "x$cv_libopus" = "xyes" ; then
    atmp="$atmp +opus " ; else atmp="$atmp -opus " ; fi
  # SMPEG is the old MP3 decoder. It is not the SDL3 player.
  if test "x$cv_libsmpeg" = "xyes" ; then
    atmp="$atmp |  +SMPEG )" ; else atmp="$atmp |  -SMPEG )" ; fi

else
#disabled Audio
  atmp=" ! Audio"
fi

# PlayAudio through SDL3 is part of the audio option, with whatever
# graphics backend was chosen. +SDL3 names that player apart from SMPEG.
if test "x$cv_libSDL3" = "xyes" && ! test "x$audio" = "xno"; then
  case "$atmp" in
    " ! Audio")
      atmp=" + Audio              : +SDL3  !OpenAL"
      ;;
    *)
      atmp=`echo "$atmp" | sed 's/^ - / + /; s/: /: +SDL3 /'`
      ;;
  esac
fi

# want voip
if test "x$voip" = "xyes" || test "x$voip" = "xon" ; then
  if test "x$cv_libvoip"         = "xyes" ; then
    vtmp=" + VOIP               : +voip"
  else
     if test "x$voip" = "xyes" ; then
        AC_MSG_ERROR("voip requires libvoip-dev")
     fi
    vtmp=" - VOIP               : -voip"
  fi

  if test "x$cv_libjvoip"         = "xyes" ; then
    vtmp="$vtmp +jvoip"
  else
     if test "x$voip" = "xyes" ; then
        AC_MSG_ERROR("voip requires libjvoip-dev")
     fi
     vtmp="$vtmp -jvoip"
  fi

  if test "x$cv_libjthread"         = "xyes" ; then
    vtmp="$vtmp +jthread"
  else
     if test "x$voip" = "xyes" ; then
        AC_MSG_ERROR("voip requires libjthread-dev")
     fi
    vtmp="$vtmp -jthread"
  fi

  if test "x$cv_libjrtp"         = "xyes" ; then
    vtmp="$vtmp +jrtp"
  else
     if test "x$voip" = "xyes" ; then
        AC_MSG_ERROR("voip requires libjrtp-dev")
     fi
    vtmp="$vtmp -jrtp"
  fi

else
#disabled Voip
  vtmp=" ! VOIP"
fi

# want database
if test "x$database" = "xyes" || test "x$database" = "xon" ; then
  if test "$cv_libodbc"        = yes ; then
    dtmp=" + Database           : +odbc"
  else
  if test "x$cv_libiodbc"       = "xyes" ; then
    dtmp=" + Database           : +iodbc"
  else
     if test "x$database" = "xyes" ; then
        AC_MSG_ERROR("database requires libodbc-dev or libiodbc-dev")
     fi
     dtmp=" - Database           : -odbc | -iodbc"
  fi
  fi
else
#disabled database
  dtmp=" ! Database"
fi

# want ssl
if test "x$ssl" = "xyes" || test "x$ssl" = "xon" ; then
  if test "x$cv_libssl"      = "xyes" ; then
     stmp=" + SSL                : +ssl"
  else
     if test "x$ssl" = "xyes" ; then
        AC_MSG_ERROR("ssl requires libssl-dev or equivalent")
     fi
     stmp=" - SSL                : -ssl"
  fi
else
#disabled ssl
  stmp=" ! SSL"
fi

# want ssh
if test "x$ssh" = "xyes" || test "x$ssh" = "xon" ; then
  if test "x$cv_libssh"      = "xyes" ; then
     sshtmp=" + SSH                : +ssh"
  else
     if test "x$ssh" = "xyes" ; then
        AC_MSG_ERROR("ssh requires libssh-dev or equivalent")
     fi
     sshtmp=" - SSH                : -ssh"
  fi
else
#disabled ssh
  sshtmp=" ! SSH"
fi

# want ffi
if test "x$ffi" = "xyes" || test "x$ffi" = "xon" ; then
  if test "x$cv_libffi"      = "xyes" ; then
     ffitmp=" + FFI                : +ffi"
  else
     if test "x$ffi" = "xyes" ; then
        AC_MSG_ERROR("ffi requires libffi-dev or equivalent")
     fi
     ffitmp=" - FFI                : -ffi"
  fi
else
#disabled ffi
  ffitmp=" ! FFI"
fi

revision=`UNICON_TOP_BUILDDIR="$ac_pwd" "$srcdir/config/scripts/version.sh" "revision"`

san_summary=""
test x"$asan" = x"yes" && san_summary="$san_summary${san_summary:+ }ASan"
test x"$tsan" = x"yes" && san_summary="$san_summary${san_summary:+ }TSan"
test x"$ubsan" = x"yes" && san_summary="$san_summary${san_summary:+ }UBSan"
test x"$msan" = x"yes" && san_summary="$san_summary${san_summary:+ }MSan"
test x"$hwasan" = x"yes" && san_summary="$san_summary${san_summary:+ }HWASan"
test -z "$san_summary" && san_summary=no

cat << EOF  > unicon-config.log
--------------------------------------------------
    $PACKAGE_STRING Configuration Summary
--------------------------------------------------
*** Build Environment
Host     :  $host_os  ($unicon_host) $unicon_osdist $unicon_osrel
CC       :  $CC
CFLAGS   :$CFLAGS
CPPFLAGS :$CPPFLAGS
LDFLAGS  :$LDFLAGS
LIBS     : $LIBS
CXX      :  $CXX  (Required only with VOIP)
CXXFLAGS : $CXXFLAGS
CFDYN    : $CFDYN
LDDYN    : $LDDYN
prefix   :  $prefix
Verbose  :  $verbosebuild
Debug    :  $debug $debugheapreport $verifyheapreport
San      :  $san_summary
Warnings :  $warn
Werror   :  $werror
Devmode  :  $devmode
Revision :  $revision

*** Features (+Available   -Missing   !Disabled)
$ctmp
$gtmp
$gdtmp
$contmp
$atmp
$vtmp
$dtmp
$stmp
$sshtmp
$ffitmp
EOF


if test "x$plugins" = "xyes" || test "x$plugins"  = "xon" ; then
  if test "x$ac_cv_search_dlopen" = "xno" ; then
    echo " - Plugins" >> unicon-config.log
  else
    echo " + Plugins" >> unicon-config.log
  fi
else
  echo " ! Plugins" >> unicon-config.log
fi

if test "x$LIBUNICON" != "x"; then
  echo " + libunicon" >> unicon-config.log
else
  echo " ! libunicon" >> unicon-config.log
fi

if test "x$iconc"  = "xyes" || test "x$iconc" = "xon" ; then
  if test "x$coniconc"      = "xyes" ; then
     echo " + Compiler: with concurrency" >> unicon-config.log
  else
     echo " + Compiler: no concurrency" >> unicon-config.log
  fi
else
  echo " ! Compiler" >> unicon-config.log
fi

if test "x$pattern" = "xyes" || test "x$pattern" = "xon" ; then
  echo " + Patterns" >> unicon-config.log
else
  echo " ! Patterns" >> unicon-config.log
fi

if test "x$ovld" = "xyes"  ||  test "x$ovld" = "xon" ; then
  echo " + Overloading" >> unicon-config.log
else
  echo " ! Overloading" >> unicon-config.log
fi

if test "x$inlinegen" = "xyes" ; then
  echo " + Inline generators" >> unicon-config.log
else
  echo " ! Inline generators" >> unicon-config.log
fi

if test "x$unicode" = "xyes" || test "x$unicode" = "xon" ; then
  echo " + Unicode" >> unicon-config.log
else
  echo " ! Unicode" >> unicon-config.log
fi

cat unicon-config.log

echo ""
echo "do make to continue the build"
echo "or make -j8 for parallel and faster build"
