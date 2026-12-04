

# save_flags(CPPFLAGS, LDFLAGS): save CPPFLAGS, LDFLAGS, CFLAGS and LIBS
# for restore_flags, then append the given CPPFLAGS and LDFLAGS (each
# word once).  LIBS is saved because AC_SEARCH_LIBS adds to it, and
# CFLAGS in case a check changes it.  No check changes CXXFLAGS between
# save_flags and restore_flags, so it is not saved.
AC_DEFUN([save_flags],
[
	TMP_CPPFLAGS=$CPPFLAGS
 	TMP_LDFLAGS=$LDFLAGS
 	TMP_CFLAGS=$CFLAGS
 	TMP_LIBS=$LIBS

	for part in $1
  	do
		FOUND=
		for itm in $CPPFLAGS -a -z $FOUND
    		do
			if test $itm = $part
      			then
				FOUND=1
      			fi
    		done

		if test -z $FOUND ; then
	   	   CPPFLAGS="$CPPFLAGS $part"     
		fi
	done

  	for part in $2
  	do
		FOUND=
		for itm in $LDFLAGS -a -z $FOUND
    		do
			if test $itm = $part
      			then
				FOUND=1
      			fi
    		done

		if test -z $FOUND ; then
	   	   LDFLAGS="$LDFLAGS $part"     
		fi
	done

])

#assuming a call was already made to save the flags
AC_DEFUN([restore_flags],
[
	CFLAGS=$TMP_CFLAGS  
	LDFLAGS=$TMP_LDFLAGS
	CPPFLAGS=$TMP_CPPFLAGS
 	LIBS=$TMP_LIBS
])

AC_DEFUN([fail_and_restore],
[
	restore_flags()
	AC_MSG_CHECKING([for lib $1])
	AC_MSG_RESULT([failed])
])

# 
# $1 libname
# $2 path to the library
# $3 headers to check 
# $4 function to check in the library
# $5 the symbol to define if the function/lib exists
# $6 lang (C or C++)
AC_DEFUN([do_lib_check],
[
if test  x$2 != "x"
then
	save_flags([-I$2/include], [-L$2/lib])
	cv_libthislib_h=yes
	AC_CHECK_HEADERS([$3], [], [cv_libthislib_h=no], [])
	if test x$cv_libthislib_h = xno ;  then
	   restore_flags()
	   save_flags([-I$2], [-L$2])
	   # dash rejects == in test and skips this branch, so a header that
	   # lives directly under DIR is never tried. Also drop the cached
	   # miss for $2/include; the check below must compile with -I$2.
	   for ac_header in $3
	   do
	     as_ac_Header=`printf "%s\n" "ac_cv_header_$ac_header" | $as_tr_sh`
	     as_fn_unset $as_ac_Header
	   done
	fi
else
	save_flags([], [])
fi
        AC_LANG_PUSH([$6])
	# If we have multiple headers, any missing one will set this to no
	cv_libthislib_h=yes
        AC_CHECK_HEADERS([$3], [], [cv_libthislib_h=no], [])
	if test x$cv_libthislib_h != xno ;  then
	  AC_SEARCH_LIBS([$4], [$1],
	     [cv_lib$1=yes
	      if test -n $5 ; then
	        AC_DEFINE([$5], [1], [Define to 1 if you have lib $1])
	      fi
	     ],
	     [cv_lib$1=no
	      fail_and_restore([$1 in ($2)])], [$7])
        else
          fail_and_restore([$1 in ($2)])
	fi
	AC_LANG_POP([$6])
])

AC_DEFUN([do_arg_with],
[
  AC_MSG_CHECKING(if $1 is wanted)
  AC_ARG_WITH([$1],
   [AS_HELP_STRING([--with-$1[[=DIR]]], [Use $1 package (DIR: custom library path)])],
   [if test x$withval != xno ; then
      AC_MSG_RESULT(yes)
      if test x$withval != xyes ; then
         $1_HOME="$withval"
      fi
    else
      AC_MSG_RESULT(no)
    fi],
   [ AC_MSG_RESULT(yes)])

])

AC_DEFUN([CHECK_ZLIB],
[
  do_arg_with([zlib])
  if test "x$with_zlib" != "xno"; then
     do_lib_check([z], [${zlib_HOME}], [zlib.h], [inflateEnd], [HAVE_LIBZ], [C])
  fi
])

AC_DEFUN([CHECK_FREETYPE],
[
do_arg_with([freetype])


if test "x$freetype_HOME" = "x" ; then
   FREETYPE_HOME=/usr/X11
   if test ! -f "${FREETYPE_HOME}/include/freetype2/freetype/freetype.h" ; then
      FREETYPE_HOME=/opt/X11
      if test -f "${FREETYPE_HOME}/include/freetype2/freetype/freetype.h" ; then
         # XQuartz: link against its library too, not just its headers
         freetype_HOME=$FREETYPE_HOME
      fi
   fi
   if test ! -f "${FREETYPE_HOME}/include/freetype2/freetype/freetype.h" ; then
      FREETYPE_HOME=/usr/local
      if test ! -f "${FREETYPE_HOME}/include/freetype2/freetype/freetype.h" ; then
        FREETYPE_HOME=/usr
      fi
   fi
#   AC_PATH_PROG(FREETYPE_CONFIG,freetype-config)   
else
   FREETYPE_HOME=$freetype_HOME
#   AC_PATH_PROG(FREETYPE_CONFIG,freetype-config,,[$freetype_HOME/bin:$PATH])
fi

if test "x$with_freetype" != "xno"; then
  ftsave_CPPFLAGS=$CPPFLAGS
#  if test -n "$FREETYPE_CONFIG"; then
#     FREETYPE_CFLAGS=`$FREETYPE_CONFIG --cflags`
#     FREETYPE_LIBS=`$FREETYPE_CONFIG --libs`
#     echo $FREETYPE_CONFIG reports cflags=$FREETYPE_CFLAGS  libs=$FREETYPE_LIBS
#  else
     FREETYPE_CFLAGS="-I$FREETYPE_HOME/include/freetype2"
#  fi

  CPPFLAGS="$CPPFLAGS $FREETYPE_CFLAGS "

  do_lib_check([freetype], [${freetype_HOME}], [freetype/fttypes.h],
			 [FT_Open_Face], [HAVE_LIBFREETYPE], [C])
   if test "x$cv_libfreetype" = "xno" ; then
      CPPFLAGS=$ftsave_CPPFLAGS
   fi
fi
])


dnl CHECK_CXX_RUNTIME: set CXX_RUNTIME_LIBS to the libraries that code
dnl built by $CXX needs when the C compiler does the final link.  Ask the
dnl C++ compiler which standard library it uses: libc++ (clang on macOS
dnl and the BSDs) or libstdc++ (GCC, and clang on most Linux systems).
dnl Where libc++ does not carry its ABI library with it, as on OpenBSD,
dnl add that too.
AC_DEFUN([CHECK_CXX_RUNTIME],
[
if test "x$CXX_RUNTIME_LIBS" = "x" ; then
   AC_MSG_CHECKING([which C++ standard library $CXX uses])
   AC_LANG_PUSH([C++])
   AC_COMPILE_IFELSE([AC_LANG_PROGRAM([[#include <cstddef>
#ifndef _LIBCPP_VERSION
#error not libc++
#endif
]], [[]])], [cxx_runtime=libc++], [cxx_runtime=libstdc++])
   AC_LANG_POP([C++])
   AC_MSG_RESULT([$cxx_runtime])
   if test "x$cxx_runtime" = "xlibc++" ; then
      CXX_RUNTIME_LIBS="-lc++"
      cxxrt_save_LIBS=$LIBS
      LIBS="$LIBS -lc++"
      AC_LANG_PUSH([C])
      AC_SEARCH_LIBS([__gxx_personality_v0], [c++abi cxxrt])
      AC_LANG_POP([C])
      LIBS=$cxxrt_save_LIBS
      case "$ac_cv_search___gxx_personality_v0" in
        -l*) CXX_RUNTIME_LIBS="$CXX_RUNTIME_LIBS $ac_cv_search___gxx_personality_v0" ;;
      esac
   else
      CXX_RUNTIME_LIBS="-lstdc++"
   fi
fi
])

AC_DEFUN([CHECK_FTGL],
[
do_arg_with([ftgl])
if test "x$with_ftgl" != "xno"; then
   do_lib_check([ftgl], [${ftgl_HOME}], [FTGL/FTGLExtrdFont.h], [_ZN6FTFaceD2Ev], [HAVE_LIBFTGL], [C++])
   if test "x$cv_libftgl" = "xyes" ; then
      # iconx is linked by the C compiler, so name the C++ runtime that
      # drawstring3d and FTGL need.
      CHECK_CXX_RUNTIME()
      LIBS="$LIBS $CXX_RUNTIME_LIBS"
   fi
fi
])

#---------------------------------------
# Checking for libogg for audio support
#---------------------------------------
AC_DEFUN([CHECK_OGG],
[
do_arg_with([ogg])
if test "x$with_ogg" != "xno"; then
   do_lib_check([ogg], [${ogg_HOME}], [ogg/ogg.h], [oggpack_write], [HAVE_LIBOGG], [C])
   do_lib_check([vorbis], [${ogg_HOME}], [vorbis/codec.h], [vorbis_info_init], [HAVE_LIBVORBIS], [C])
   do_lib_check([vorbisfile], [${ogg_HOME}], [vorbis/vorbisfile.h], [ov_open], [HAVE_LIBVORBISFILE], [C])
fi
])

#------------------------------------------------
# Checking for the SDL library for Audio Support
#------------------------------------------------
AC_DEFUN([CHECK_SDL],
[
do_arg_with([SDL])
if test "x$with_SDL" != "xno"; then
   do_lib_check([SDL], [${SDL_HOME}], [SDL/SDL_audio.h], [SDL_AudioInit], [HAVE_LIBSDL], [C])
fi
])

#-----------------------------------------------------------
# Checking for libsmpeg, it supports OpenAL for Playing MP3
#-----------------------------------------------------------
AC_DEFUN([CHECK_SMPEG],
[
do_arg_with([smpeg])
if test "x$with_smpeg" != "xno"; then
   do_lib_check([smpeg], [${smpeg_HOME}], [smpeg.h], [SMPEG_playAudio], [HAVE_LIBSMPEG], [C])
fi
])

#---------------------------------------
# Checking for OpenAL for audio support
#---------------------------------------
AC_DEFUN([CHECK_OPENAL],
[
do_arg_with([openal])
if test "x$with_openal" != "xno"; then
  do_lib_check([openal], [${openal_HOME}], [AL/al.h], [alGetSourceiv], [HAVE_LIBOPENAL], [C])
  do_lib_check([alut],   [${openal_HOME}], [AL/alut.h], [alutGetMajorVersion], [HAVE_LIBALUT], [C])
fi
])

AC_DEFUN([CHECK_VOICE],
[
do_arg_with([jvoip])
#JVOIPLIB_HOME=bin
save_flags([], [-L${JVOIPLIB_HOME}])
AC_LANG_PUSH([C++])
#  _ZN7JThread13ThreadStartedEv
AC_CHECK_LIB(jrtp, _ZN9RTPPacket5ClearEv, [cv_libjrtp=yes], [cv_libjrtp=no])
AC_CHECK_LIB(jthread, _ZN6JMutex4InitEv, [cv_libjthread=yes], [cv_libjthread=no])
AC_CHECK_LIB(jvoip, _Z19JVOIPGetErrorStringi, [cv_libjvoip=yes], [cv_libjvoip=no])
AC_CHECK_LIB(voip, _Z11dummy_printc, [cv_libvoip=yes], [cv_libvoip=no])
#AC_MSG_CHECKING(jvoiplib in ${JVOIPLIB_HOME})

if test "x$cv_libjvoip" = "xyes" -a "x$cv_libjthread" = "xyes" -a "x$cv_libjrtp" = "xyes" -a "x$cv_libjvoip" = "xyes"
        then
                #
                # If all libraries were found, use them
                #
                AC_MSG_RESULT(ok)
		AC_CHECK_LIB(jrtp, _ZN9RTPPacket5ClearEv)
		AC_CHECK_LIB(jthread, _ZN6JMutex4InitEv)
		AC_CHECK_LIB(jvoip, _Z19JVOIPGetErrorStringi)
		AC_CHECK_LIB(voip, _Z11dummy_printc)
		CHECK_CXX_RUNTIME()
		JV_LDFLAGS=" -L../../bin -lvoip -ljvoip -ljthread -ljrtp -lpthread $CXX_RUNTIME_LIBS "
else
                #
                # If either header or library was not found, revert and bomb
                #
		JV_LDFLAGS=
		fail_and_restore([voip in $JVOIPLIB_HOME])
fi

AC_LANG_POP([C++])

])


AC_DEFUN([CHECK_XLIB],
[
do_arg_with([xlib])

if test "x$with_xlib" != "xno"; then
  if test "x$xlib_HOME" = "x" ; then
    XLIB_HOME=/usr/X11
    if test ! -f "${XLIB_HOME}/include/X11/Xlib.h" ; then
       XLIB_HOME=/usr/X11R6
       if test ! -f "${XLIB_HOME}/include/X11/Xlib.h" ; then
          XLIB_HOME=/usr/openwin
	  if test ! -f "${XLIB_HOME}/include/X11/Xlib.h" ; then
	     XLIB_HOME=/opt/X11
	     if test ! -f "${XLIB_HOME}/include/X11/Xlib.h" ; then
	        XLIB_HOME=/usr/local
             fi
	  fi
       fi
    fi
  else
    XLIB_HOME=$xlib_HOME
  fi

  do_lib_check([X11], [${XLIB_HOME}], [X11/Xlib.h X11/Xos.h X11/Xutil.h X11/Xatom.h],
		    [XAllocColorCells], [HAVE_LIBX11], [C])
fi
])


AC_DEFUN([CHECK_JPEG],
[
do_arg_with([jpeg])
if test "x$with_jpeg" != "xno"; then
  do_lib_check([jpeg], [${jpeg_HOME}], [jpeglib.h jerror.h], [jpeg_destroy_decompress], [HAVE_LIBJPEG], [C])
fi
])

AC_DEFUN([CHECK_PNG],
[
do_arg_with([png])
if test "x$with_png" != "xno"; then
   do_lib_check([png], [${png_HOME}], [png.h], [png_read_image], [HAVE_LIBPNG], [C])
fi
])

AC_DEFUN([CHECK_PTHREAD],
[
  do_arg_with([pthread])
  if test "x$with_pthread" != "xno"; then
    do_lib_check([pthread], [${pthread_HOME}], [pthread.h], [pthread_create], [HAVE_LIBPTHREAD], [C])
  fi
])


AC_DEFUN([CHECK_OPENSSL],
[
do_arg_with([ssl])
if test "x$with_ssl" != "xno"; then
  # Homebrew keeps OpenSSL under a keg-only prefix (not on default -I/-L).
  if test "x$ssl_HOME" = "x"; then
    if test -f /opt/homebrew/opt/openssl/include/openssl/ssl.h; then
      ssl_HOME=/opt/homebrew/opt/openssl
    elif test -f /usr/local/opt/openssl/include/openssl/ssl.h; then
      ssl_HOME=/usr/local/opt/openssl
    elif test -f /usr/local/include/openssl/ssl.h; then
      ssl_HOME=/usr/local
    fi
  fi
  # MinGW --static builds need Windows system libs that OpenSSL references.
  ssl_extralibs=
  if test "x$unicon_os" = "xwindows"; then
    ssl_extralibs="-lcrypt32 -lws2_32 -lgdi32 -ladvapi32 -luser32"
  fi
  do_lib_check([crypto], [${ssl_HOME}], [openssl/bio.h], [BIO_read], [HAVE_LIBCRYPTO], [C], [${ssl_extralibs}])
  do_lib_check([ssl], [${ssl_HOME}], [openssl/ssl.h], [SSL_library_init], [HAVE_LIBSSL], [C], [-lcrypto ${ssl_extralibs}])
  if test "x$cv_libssl" != "xyes" ; then
    do_lib_check([ssl], [${ssl_HOME}], [openssl/ssl.h], [OPENSSL_init_ssl], [HAVE_LIBSSL], [C], [-lcrypto ${ssl_extralibs}])
  fi
fi
#        AC_CHECK_HEADER(openssl/bio.h, [openssl_cv_bio_h=yes], [openssl_cv_bio_h=no])
])


AC_DEFUN([CHECK_LIBSSH],
[
do_arg_with([libssh])
if test "x$with_libssh" != "xno"; then
  # FreeBSD and Homebrew keep headers under a non-default prefix.
  # Without -I/-L, later compiles can miss <libssh/libssh.h>.
  if test "x$libssh_HOME" = "x"; then
    if test -f /usr/local/include/libssh/libssh.h; then
      libssh_HOME=/usr/local
    elif test -f /opt/homebrew/include/libssh/libssh.h; then
      libssh_HOME=/opt/homebrew
    fi
  fi
  # libssh depends on OpenSSL; MinGW --static also needs Windows system libs.
  ssh_extralibs=
  if test "x$unicon_os" = "xwindows"; then
    ssh_extralibs="-lssl -lcrypto -lcrypt32 -lws2_32 -lgdi32"
  fi
  do_lib_check([ssh], [${libssh_HOME}], [libssh/libssh.h], [ssh_new], [HAVE_LIBSSH], [C], [${ssh_extralibs}])
fi
])


AC_DEFUN([CHECK_OPENGL],
[

do_arg_with([opengl])

if test "x$with_opengl" != "xno"; then

  if test  "x$opengl_HOME" != "x" ; then
    save_flags([-I${opengl_HOME}], [-L${opengl_HOME}/lib])
  else
    save_flags([], [])
  fi
  
  AC_LANG_PUSH([C])

  AC_CHECK_HEADERS([GL/gl.h GL/glu.h], [], [cv_opengl_h=no])
  AC_CHECK_LIB(GL, glAccum, [cv_libGL=yes], [cv_libGL=no])
  AC_CHECK_LIB(GLU, gluBeginCurve, [cv_libGLU=yes], [cv_libGLU=no], [-lGL])

  if test "x$cv_libX11" = "xyes" ; then
     AC_CHECK_HEADER(GL/glx.h, [cv_glx_h=yes], [cv_glx_h=no])
  else
    cv_glx_h="yes"
  fi

  if test "x$cv_libGL" = "xyes" -a "x$cv_libGLU" = "xyes" -a "x$cv_opengl_h" != "xno" -a "x$cv_glx_h" = "xyes" ; then

       if test  "x$opengl_HOME" != "x" ; then
	        GL_CFLAGS=" -I${opengl_HOME}/include"
	        GL_LDFLAGS=" -L${opengl_HOME}/lib"
       else
	        GL_CFLAGS=
	        GL_LDFLAGS=
       fi
  		AC_CHECK_LIB(m, cos)
  		AC_CHECK_LIB(GL, glAccum)
  		AC_CHECK_LIB(GLU, gluBeginCurve)
		cv_opengl=yes
  else
	        GL_CFLAGS=
	        GL_LDFLAGS=
		cv_opengl=no
		fail_and_restore([OpenGL])
  fi
  AC_LANG_POP([C])
fi
])

AC_DEFUN([CHECK_ODBC],
[
do_arg_with([odbc])
if test "x$with_odbc" != "xno"; then
  do_lib_check([iodbc], [${odbc_HOME}], [sqlext.h], [SQLAllocConnect], [HAVE_LIBIODBC], [C])

  if test "x$cv_libiodbc" != "xyes" ; then
    do_lib_check([odbc], [${odbc_HOME}], [sqlext.h], [SQLConnect], [HAVE_LIBODBC], [C])
  fi
fi
])

AC_DEFUN([CHECK_ODBC32],
[
do_arg_with([odbc])
if test "x$with_odbc" != "xno"; then

if test  x${odbc_HOME} != "x"
then
	save_flags([-I${odbc_HOME}/include -I${odbc_HOME}], [-L${odbc_HOME}/lib])
else
	save_flags([], [])
fi
        AC_LANG_PUSH([C])
	# If we have multiple headers, any missing one will set this to no
	cv_libodbc32_h=yes
	AC_CHECK_HEADERS([sqlext.h], [], [cv_libodbc32_h=no],
        [[
          #include <windows.h>
    	  #include <sqlext.h>
        ]])

	if test x$cv_libodbc32_h != xno ;  then
	  AC_SEARCH_LIBS([SQLConnect], [odbc32],
	     [cv_libodbc=yes
	      AC_DEFINE([HAVE_LIBODBC], [1], [Define to 1 if you have lib odbc])
	     ],
	     [cv_libodbc=no
	       fail_and_restore([odbc32 in (${odbc_HOME})])
	     ],
	     [])
        else
          fail_and_restore([odbc32 in (${odbc_HOME})])
        fi
	AC_LANG_POP([C])
fi
])

AC_DEFUN([AC_VAR_TIMEZONE_EXTERNALS],
[  AC_REQUIRE([AC_STRUCT_TIMEZONE])dnl
   AC_CACHE_CHECK(for timezone external, mb_cv_var_timezone,
   [  AC_LINK_IFELSE(
      [AC_LANG_PROGRAM([[#include <time.h>]],
               [[return (int)timezone;]])],
      mb_cv_var_timezone=yes,
      mb_cv_var_timezone=no
      )
   ])
   AC_CACHE_CHECK(for altzone external, mb_cv_var_altzone,
   [  AC_LINK_IFELSE(
      [AC_LANG_PROGRAM([[#include <time.h>]],
               [[return (int)altzone;]])],
      mb_cv_var_altzone=yes,
      mb_cv_var_altzone=no
      )
   ])
   AC_CACHE_CHECK(for daylight external, mb_cv_var_daylight,
   [  AC_LINK_IFELSE(
      [AC_LANG_PROGRAM([[#include <time.h>]],
               [[return (int)daylight;]])],
      mb_cv_var_daylight=yes,
      mb_cv_var_daylight=no
      )
   ])
   if test $mb_cv_var_timezone = yes; then
      AC_DEFINE([HAVE_TIMEZONE], 1,
              [Define if you have the external `timezone' variable.])
   fi
   if test $mb_cv_var_altzone = yes; then
      AC_DEFINE([HAVE_ALTZONE], 1,
              [Define if you have the external `altzone' variable.])
   fi
   if test $mb_cv_var_daylight = yes; then
      AC_DEFINE([HAVE_DAYLIGHT], 1,
              [Define if you have the external `daylight' variable.])
   fi
])

AC_DEFUN(AC_CHECK_GLOBAL,
[for ac_global in $1
do
   ac_tr_global=HAVE_`echo $ac_global | tr 'abcdefghijklmnopqrstuvwxyz' 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'`
   AC_MSG_CHECKING([for global variable ${ac_global}])
   AC_CACHE_VAL(ac_cv_global_$ac_global,
   [
    AC_LINK_IFELSE(dnl
    [AC_LANG_PROGRAM([[/* no includes */]],
               [[extern long int $ac_global; return (int)$ac_global]])],
    eval "ac_cv_global_${ac_global}=yes",
    eval "ac_cv_global_${ac_global}=no"
    )
dnl   ]
   )
  if eval "test \"`echo '$ac_cv_global_'$ac_global`\" = yes"; then
    AC_MSG_RESULT(yes)
    AC_DEFINE_UNQUOTED($ac_tr_global)
  else
    AC_MSG_RESULT(no)
  fi
done
])

#------------------------------------------------------------
# pkg_home(var, module): when --with-var=DIR was not given, take
# var_HOME from pkg-config's prefix for module.  Skips /usr, which
# the compiler searches anyway.  Homebrew and other private
# prefixes on macOS are found this way.
#------------------------------------------------------------
AC_DEFUN([pkg_home],
[
if test "x$$1_HOME" = "x" ; then
  AC_PATH_PROG([PKG_CONFIG], [pkg-config])
  if test -n "$PKG_CONFIG" && $PKG_CONFIG --exists $2 ; then
    pkg_prefix=`$PKG_CONFIG --variable=prefix $2`
    if test -n "$pkg_prefix" && test "x$pkg_prefix" != "x/usr" ; then
      $1_HOME=$pkg_prefix
    fi
  fi
fi
])

#------------------------------------------------
# SDL3, for the SDL graphics backend
#------------------------------------------------
AC_DEFUN([CHECK_SDL3],
[
do_arg_with([SDL3])
if test "x$with_SDL3" != "xno"; then
  pkg_home([SDL3], [sdl3])
  do_lib_check([SDL3], [${SDL3_HOME}], [SDL3/SDL.h], [SDL_CreateWindow], [HAVE_LIBSDL3], [C])
  # Windows builds link with --static, which skips SDL3's DLL import
  # library unless it is named outright
  if test "x$cv_libSDL3" != "xyes" -a "ms$unicon_os" = "mswindows" ; then
    if test "x$SDL3_HOME" != "x" ; then
      save_flags([-I${SDL3_HOME}/include], [-L${SDL3_HOME}/lib], [])
    else
      save_flags([], [], [])
    fi
    LIBS="-l:libSDL3.dll.a $LIBS"
    AC_MSG_CHECKING([for SDL3 through its import library])
    AC_LINK_IFELSE([AC_LANG_PROGRAM([[#include <SDL3/SDL.h>]],
                                    [[SDL_CreateWindow("", 1, 1, 0);]])],
      [cv_libSDL3=yes
       AC_MSG_RESULT([yes])
       AC_DEFINE([HAVE_LIBSDL3], [1], [Define to 1 if you have lib SDL3])],
      [AC_MSG_RESULT([no])
       restore_flags()])
  fi
fi
])

#------------------------------------------------
# fontconfig, optional for the SDL graphics backend
#------------------------------------------------
AC_DEFUN([CHECK_FONTCONFIG],
[
do_arg_with([fontconfig])
if test "x$with_fontconfig" != "xno"; then
  pkg_home([fontconfig], [fontconfig])
  do_lib_check([fontconfig], [${fontconfig_HOME}], [fontconfig/fontconfig.h], [FcFontMatch], [HAVE_LIBFONTCONFIG], [C])
fi
])

AC_DEFUN([CHECK_XFT],
[
do_arg_with([Xft])
if test "x$with_Xft" != "xno"; then
  do_lib_check([Xft], [${Xft_HOME}], [X11/Xft/Xft.h], [XftFontOpenPattern], [HAVE_LIBXFT], [C])
  #
  # Xft fontconfig patterns (FcPattern*) need libfontconfig at link time.
  #
  if test "x$cv_libXft" = "xyes"; then
    AC_SEARCH_LIBS([FcPatternCreate], [fontconfig], [],
      [AC_MSG_WARN([libfontconfig not found; Xft may fail to link])])
  fi
fi
])

# libXpm is usually installed next to libX11, so look where CHECK_XLIB
# found that unless --with-xpm=DIR says otherwise.
AC_DEFUN([CHECK_XPM],
[
do_arg_with([xpm])
if test "x$with_xpm" != "xno"; then
  if test "x$xpm_HOME" = "x" ; then
    xpm_HOME=$XLIB_HOME
  fi
  do_lib_check([Xpm], [${xpm_HOME}], [X11/xpm.h], [XpmReadFileToPixmap], [HAVE_LIBXPM], [C])
  if test "x$cv_libXpm" = "xyes" ; then
    # iconc compiles user programs that include <X11/xpm.h> and links -lXpm.
    # Those compiles do not see the -I/-L saved for this build. When the
    # header is under xpm_HOME, pass that prefix through. A hit on the
    # compiler default path leaves xpm_HOME pointing at a prefix that does
    # not contain the header, and iconc keeps its default search path.
    if test -f "${xpm_HOME}/include/X11/xpm.h" ; then
      AC_DEFINE_UNQUOTED([ICONC_XPM_FLAGS],
        ["-I${xpm_HOME}/include -L${xpm_HOME}/lib"],
        [Include and library paths so iconc can find libXpm.])
    elif test -f "${xpm_HOME}/X11/xpm.h" ; then
      AC_DEFINE_UNQUOTED([ICONC_XPM_FLAGS],
        ["-I${xpm_HOME} -L${xpm_HOME}"],
        [Include and library paths so iconc can find libXpm.])
    fi
  else
    AC_MSG_WARN([libXpm not found: building without XPM image support])
  fi
fi
])

AC_DEFUN([AC_CFLAG], [{
	AC_LANG_PUSH([C])
	ac_c_flag_save="$CFLAGS"
	CFLAGS="$CFLAGS $1"
	AC_MSG_CHECKING([[whether $CC supports $1]])
	AC_COMPILE_IFELSE(
		[AC_LANG_PROGRAM([[]])],
		[
			AC_MSG_RESULT([yes])
			m4_if([$3], [], [],
			[
				CFLAGS="$ac_c_flag_save"
				$3
			])
		],
		[
			CFLAGS="$ac_c_flag_save"
			AC_MSG_RESULT([no])
			$2
		])
	AC_LANG_POP([C])
	}])

dnl Same as AC_CFLAG but for the C++ compiler (CXX / CXXFLAGS). Use for flags that
dnl should apply to both C and C++ builds (see GitHub issue #577).
AC_DEFUN([AC_CXXFLAG], [{
	AC_LANG_PUSH([C++])
	ac_cxx_flag_save="$CXXFLAGS"
	CXXFLAGS="$CXXFLAGS $1"
	AC_MSG_CHECKING([[whether $CXX supports $1]])
	AC_COMPILE_IFELSE(
		[AC_LANG_PROGRAM([[]])],
		[
			AC_MSG_RESULT([yes])
			m4_if([$3], [], [],
			[
				CXXFLAGS="$ac_cxx_flag_save"
				$3
			])
		],
		[
			CXXFLAGS="$ac_cxx_flag_save"
			AC_MSG_RESULT([no])
			$2
		])
	AC_LANG_POP([C++])
	}])
