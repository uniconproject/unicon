# SDL graphics

The SDL backend draws Unicon's 2D graphics through SDL3 and FreeType, and 3D
through OpenGL. It is the default on macOS when SDL3 and FreeType are found.
On other systems X11 stays the default, and configure falls back to SDL when
X11 is missing and SDL3 and FreeType are found. MS Windows keeps its own
graphics. To select SDL anywhere:

```
./configure --enable-sdl-graphics
```

fontconfig is optional. When it is installed, it is used to find fonts.
Libraries outside the compiler's default search path are passed as
`--with-SDL3=DIR` and `--with-freetype=DIR` (the directory that contains
`include` and `lib`).

On Windows the SDL backend does not provide the functions that only the
native backend has, such as `WinButton()` and `WinOpenDialog()`.
`WinAssociate()` and `WinPlayMedia()` do not depend on the native backend
and are available. `_MS_WINDOWS` and `_WIN32` are defined only with native
graphics, so a program that plays sound with either backend tests
`_MS_WINDOWS_NT`:

```
$ifdef _MS_WINDOWS_NT
   WinPlayMedia("fire.wav")
$endif
```

A `.mid` or `.rmi` file stops the one `WinPlayMedia()` was already playing.

## Fonts

Text is always antialiased. On MS Windows the fonts are those of native
graphics; see [Windows](#windows). Elsewhere fonts are chosen and sized as
the X11 backend does with `aa=on` (Xft), so a program measures the same
under both:

- `fixed`, `mono`, `typewriter`, `sans` and `serif` ask fontconfig for the
  same families Xft does. A fontconfig alias named `Unicon fixed`,
  `Unicon mono`, `Unicon typewriter`, `Unicon sans` or `Unicon serif`
  picks the face for that family.
- Sizes are pixel heights. A spec the core X path opens a font for
  (`fixed`, `mono`, `typewriter`, `sans`, `serif`, `courier`, `helvetica`,
  `lucidatypewriter` or `times`; plain, bold, italic or both; unsized or 5
  to 72 pixels) is laid out as that core font: its ascent, descent,
  `fwidth` and every character's width come from a table of the core
  fonts (`src/common/coretab.h`, written by `mkcorefont.icn`), and each
  glyph is drawn where that font puts the character. A face wider than
  the core font is set smaller to fit. Text therefore measures as it does
  with the classic X fonts, with or without an X server. The cell still
  reaches down to the face's underscore, which can lower the baseline by
  a pixel or two.
- Other sizes and styles are sized from the face. An explicitly sized
  `fixed` (`fixed,12`), or any font with the `mono` style, is a cell
  height: its ascent and descent are trimmed to sum to the size. The
  `mono` family keeps its face's own height, as the core lucidatypewriter
  cells are taller than their size. `typewriter` is a cell height at any
  size, as the core courier font is. An unsized `fixed` is opened at the
  largest size whose cells fit in 6x13 and keeps a 13-pixel cell. Other
  fonts round their ascent and descent to the nearest pixel, and `fwidth`
  is the widest Latin-1 character, as for a core X font. Every cell
  reaches down to the underscore.
- Glyphs are hinted as fontconfig's settings for the face say (`hinting`,
  `hintstyle`, `autohint`), as Xft hints them; small mono text is fully
  hinted, as with Xft. Text therefore renders as it does under Xft.
- `fc:` followed by a fontconfig pattern (`fc:DejaVu Sans:bold:pixelsize=18`)
  names a font directly.
- A family that is not installed, and has no stand-in, gets fontconfig's
  default face, as with Xft (without fontconfig, the sans face). A font
  file that does not exist still fails.
- `WAttrib("aa")` is `on`. Setting `aa` to `on` or `off` succeeds and
  changes nothing.

Without fontconfig, fonts are looked for in the usual system font
directories, preferring faces with Helvetica/Arial, Times and Courier
metrics, and `fc:` names fail.

## Threads

Any thread may draw in a 2D window. On macOS, where the window system may
only be used from the main thread, other threads cannot open windows (2D or
3D) or read the clipboard, and their changes to a window, such as its size,
label or cursor, take effect when the main thread next handles events. Only
the main thread receives events there.

On MS Windows, a window's events reach it only while the thread that opened
it is waiting for events, so a program that reads a window's events from
another thread should open the window in that thread.

A 3D window is drawn only by the thread that opened it: its OpenGL context
is current in one thread at a time, and drawing from another thread may do
nothing.

## 3D windows

A shown 3D window is an OpenGL window: each frame is copied on the
graphics card from the window's frame buffer to the screen, and nothing is
read back unless the program reads pixels (`Pixel()`, `WriteImage()`,
`CopyArea()` from the window) or draws 2D on the frame. The frame of a 3D
subwindow is copied over its parent's picture the same way, unless another
subwindow lies over it. A 3D window that has subwindows still reads each
frame back.
`UNICON_GLDIRECT=0` reads every frame back, as before.

`UNICON_VSYNC=1` makes each frame wait for the display's refresh, `0`
does not wait, and `-1` waits unless the frame is late (or waits, where
the driver cannot tell). Unset, the driver's setting holds, as on X11.

`UNICON_GLES=1` draws 3D windows with OpenGL ES 3.0 instead of the OpenGL
core profile. On X11 SDL then
makes its OpenGL contexts with EGL. What is drawn is the same;
`WAttrib(w, "glversion")` begins with `OpenGL ES`.

With OpenGL ES the vertices of each draw go into a small buffer of their
own, as some drivers for phones take milliseconds for each write to a large
one. Elsewhere all draws share one buffer. `UNICON_3DSTREAM=apart` or `one`
in the environment chooses the way for the frames drawn from then on. Either
way the vertices of a frame's overlay and of its see-through polygons, lines
and points are written together, once, into a buffer of their own.

## Touch screens

With `t` in `inputmask`, each finger on a touch screen is reported as a left
mouse button of its own, and `&touch.finger` tells which one it is. Without
it the first finger is the mouse. With `g` the gestures `&tap`, `&hold`,
`&swipe` and `&pinch` are events. `&touch` is a record of what is known of a
finger or a gesture. `Touches(w)` generates the fingers that are down now,
and `KeyPressed(w)` the keys.

`WAttrib(w, "dpi")` is how many pixels of the window make an inch, 96 times
the scale of the display: the size that the system wants things to look, not a
measured one. `WAttrib(w, "safearea")` is the part of the window that is
clear of what the system puts in front of it, as `WxH+X+Y`; on a desktop it
is the whole window.

`getsensor()` reads the accelerometer and gyroscope that SDL finds, and turns
their values with the display. It fails on a computer without them. It also
reads the battery, on phones and laptops.

## Linux

Install the SDL3 and FreeType development packages, and fontconfig if you
want it. For example:

Debian/Ubuntu:

```
apt install pkg-config libsdl3-dev libfreetype6-dev libfontconfig1-dev libharfbuzz-dev
```

Fedora/CentOS (on some CentOS versions, use `yum` instead of `dnf`):

```
dnf install pkgconf-pkg-config SDL3-devel freetype-devel fontconfig-devel
```

Then:

```
./configure --enable-sdl-graphics
```

## FreeBSD

Install SDL3, FreeType and pkg-config from packages, and fontconfig if you
want it, then configure for SDL and build with GNU make:

```
pkg install pkgconf sdl3 freetype2 fontconfig
./configure --enable-sdl-graphics
gmake
```

## Haiku

Install SDL3 and FreeType with their development packages, then configure
for SDL:

```
./configure --enable-sdl-graphics
make
```

configure finds the FreeType headers in `/system/develop/headers/freetype2`
through pkg-config, or directly if pkg-config is not installed.

## macOS

With Homebrew, including JPEG and PNG:

```
brew install pkg-config sdl3 freetype jpeg-turbo libpng
./configure
```

configure then builds the SDL backend. No X server is needed. Without SDL3,
configure falls back to X11, which needs the XQuartz package from
https://www.xquartz.org/. `./configure --disable-sdl-graphics` asks for X11
even when SDL3 is installed.

SDL3 can also come from the official macOS disk image (`SDL3-<version>.dmg`
on the [SDL releases page](https://github.com/libsdl-org/SDL/releases)).
Open the image so it mounts at `/Volumes/SDL3`. The image is an Xcode
xcframework; configure looks for `SDL3/SDL.h` and `-lSDL3`, so install the
macOS framework as a normal library prefix. Copy the files off the image
before linking: the library on the mounted volume is not valid to load, and
its install name is `@rpath/SDL3.framework/Versions/A/SDL3`, which a Unicon
executable will not find.

```
FW="/Volumes/SDL3/SDL3.xcframework/macos-arm64_x86_64/SDL3.framework"
PREFIX="$HOME/opt/sdl3"
mkdir -p "$PREFIX/include/SDL3" "$PREFIX/lib"
cp -R "$FW/Headers/." "$PREFIX/include/SDL3/"
cp "$FW/SDL3" "$PREFIX/lib/libSDL3.dylib"
install_name_tool -id "$PREFIX/lib/libSDL3.dylib" "$PREFIX/lib/libSDL3.dylib"
codesign --force --sign - "$PREFIX/lib/libSDL3.dylib"
hdiutil detach "/Volumes/SDL3"
```

FreeType is not on that image. Build it from the source tarball on the
[FreeType download page](https://freetype.org/download) (the files are also at
`https://download.savannah.gnu.org/releases/freetype/`). `2.15.0` is the
current stable release:

```
FTVER=2.15.0
curl -fsSL -o "freetype-$FTVER.tar.xz" \
  "https://download.savannah.gnu.org/releases/freetype/freetype-$FTVER.tar.xz"
tar -xJf "freetype-$FTVER.tar.xz"
cd "freetype-$FTVER"
./configure --prefix="$HOME/opt/freetype"
make -j
make install
cd ..
```

Point configure at both prefixes:

```
./configure --enable-sdl-graphics \
  --with-SDL3="$HOME/opt/sdl3" --with-freetype="$HOME/opt/freetype"
```

JPEG and PNG are optional. The macOS SDK supplies zlib and neither image
library. libjpeg-turbo publishes a prebuilt macOS disk image,
`libjpeg-turbo-3.2.1.dmg`, on the
[3.2.1 release](https://github.com/libjpeg-turbo/libjpeg-turbo/releases/tag/3.2.1).
Open it and run the installer. That places `jpeglib.h` and `libjpeg` in
`/opt/libjpeg-turbo`. libpng publishes source only. `1.6.59` is the current
stable release, and the zlib already on macOS is enough to build it:

```
PNGVER=1.6.59
curl -fsSL -L -o "libpng-$PNGVER.tar.xz" \
  "https://downloads.sourceforge.net/project/libpng/libpng16/$PNGVER/libpng-$PNGVER.tar.xz"
tar -xJf "libpng-$PNGVER.tar.xz"
cd "libpng-$PNGVER"
./configure --prefix="$HOME/opt/libpng"
make -j
make install
cd ..
```

Pass both prefixes along with SDL3 and FreeType:

```
./configure --enable-sdl-graphics \
  --with-SDL3="$HOME/opt/sdl3" --with-freetype="$HOME/opt/freetype" \
  --with-jpeg=/opt/libjpeg-turbo --with-png="$HOME/opt/libpng"
```

## Windows

Under MSYS2 UCRT64, install SDL3, FreeType, and pkg-config. The Windows build
links both into the executable, so a program does not need `SDL3.dll` or
`libfreetype-6.dll`. FreeType's static library also needs HarfBuzz,
Graphite, Brotli, and bzip2. Graphite is C++, so this SDL link also includes
the C++ runtime; the SDL backend is what needs it. Windows system DLLs,
including the Universal C Runtime, remain. Pass `--with-graphics-libs=shared` to link
the DLLs instead. A program then needs `SDL3.dll`, `libfreetype-6.dll`,
and the libraries FreeType loads (HarfBuzz, Brotli, bzip2, libpng, and
zlib). Keep the UCRT64 `bin` directory on `PATH`, or copy those DLLs
next to the program.

Programs written for native MS Windows graphics keep their colors and
their layouts with the SDL backend:

- The default gamma is 2.2, as with native graphics (elsewhere it is
  X11's 2.2763), so a color name or value gives the same pixel.
- A font spec gets the font native graphics gives it, from GDI: the
  window's default font is a fixed-pitch one with lines 16 pixels high
  (Courier New, 8x16), `mono` is Lucida Console, `typewriter` Courier New,
  `sans` Arial, `serif` Times New Roman and `fixed` Lucida Sans, and any
  other family is the installed font of that name, or what GDI picks in
  its place. A size is the height of a line, 14 if none is given. The
  ascent, descent, `fwidth`, leading and every text width are the ones
  native graphics reports, so text windows and dialogs are the size they
  were. The core X font sizes described under [Fonts](#fonts) do not apply.
- As with native graphics, a new window's font is called `fixed` but is
  not the font `Font("fixed")` opens, and `Clone()` gives the clone the
  latter, with its line height. `ICONFONT` names the face of the default
  font, not a font spec.
- Glyphs are GDI's, drawn with the smoothing the system is set to. The
  colored edges of ClearType come out grey, so text is as dark and as
  wide as with native graphics but not identical pixel for pixel.
- A font file (`Font("C:/fonts/x.ttf,12")`) is still opened with FreeType.

Shapes are not drawn as GDI draws them: lines, arcs and fill patterns
follow X11's rules, as the SDL backend does everywhere, so wide lines
have square ends where native graphics rounds them. `WAttrib()` gives
`display`, `pointer` and `depth` as the SDL backend does elsewhere.

SDL3 is packaged for the current UCRT64 GCC. `mingw-w64-ucrt-x86_64-sdl3`
depends on `mingw-w64-ucrt-x86_64-gcc-libs` from that toolchain, and the
installed `gcc` is pinned to the `gcc-libs` version it was built with. On an
older environment `pacman -S` of SDL3 stops at that pin. Update first:

```
pacman -Syu
```

The first run updates the MSYS2 runtime and closes every MSYS2 window. Open a
new UCRT64 shell and run `pacman -Syu` again. When the core upgrade and the
full upgrade both report that there is nothing to do, install SDL3 and the
libraries the static link needs:

```
pacman -S mingw-w64-ucrt-x86_64-pkgconf mingw-w64-ucrt-x86_64-sdl3 \
  mingw-w64-ucrt-x86_64-freetype mingw-w64-ucrt-x86_64-harfbuzz \
  mingw-w64-ucrt-x86_64-graphite2 mingw-w64-ucrt-x86_64-brotli \
  mingw-w64-ucrt-x86_64-bzip2
./configure --build=x86_64-w64-mingw32 --enable-sdl-graphics
```
