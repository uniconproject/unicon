# Unicon

Unicon is a very high level programming language descended from [Icon](https://www.cs.arizona.edu/icon/): expression-based, **goal-directed** evaluation, rich string and structure handling, and integrated graphics and systems programming features. It is a **general-purpose** language with object-oriented extensions, concurrency, and database and network libraries, used for teaching, research, and applications. It runs on many operating systems (Linux, Windows, macOS, BSD) and on common CPU architectures (e.g. i386, amd64, arm64).

**License:** the project is distributed under the **GNU General Public License**; see the [COPYING](COPYING) file in this repository (Debian packaging references **GPL-2+** in `debian/copyright`).

## Contents

- [Documentation](#documentation)
- [Installation](#installation)
- [Build Instructions](#build-instructions)
- [SDL graphics](#sdl-graphics)
- [Contributing](#contributing)
- [Help](#help)

## Documentation

Shipped manuals, technical reports, and other files are indexed under **[`doc/`](doc/)** (the documentation index — use its table of contents for the full list). On [unicon.sourceforge.io](https://unicon.sourceforge.io/), **[Books](https://unicon.sourceforge.io/ubooks.html)** lists editions and free PDFs (including *Programming with Unicon* and related titles), and **[Unicon Programming](https://unicon.sourceforge.io/up/index.html)** is an example-oriented online guide. **[Rosetta Code](https://rosettacode.org/wiki/Category:Unicon)** has Unicon solutions for many programming tasks. More technical reports and resources are linked from the project site.

**GitHub Pages:** [uniconproject.github.io/unicon](https://uniconproject.github.io/unicon/) (this README) · **[download packages](https://uniconproject.github.io/unicon/downloads/)** · **[`doc/`](doc/)** for the documentation index · **[Technical Reports](doc/utr/html/)** (RST UTRs).

### Editors and IDEs

**Syntax highlighting:** [`config/editor/`](config/editor/) ships highlighting and editor integration files for several environments (GNU Emacs, Sublime Text, Notepad++, and others); see [`config/editor/README`](config/editor/README) for installation notes.

**Visual Studio Code:** the **[`.vscode/`](https://github.com/uniconproject/unicon/tree/master/.vscode)** directory in this repository holds workspace settings (tasks, launch, optional recommendations). Unicon support is available in three extensions: [**Unicon Helper**](https://marketplace.visualstudio.com/items?itemName=jafar.unicon-lsp), [**Unicon Debugger**](https://marketplace.visualstudio.com/items?itemName=jafar.unicon-debugger), and [**Unicon Syntax**](https://marketplace.visualstudio.com/items?itemName=jafar.unicon-syntax) — or search the [Marketplace](https://marketplace.visualstudio.com/search?term=unicon&target=VSCode) for “Unicon”.


## Installation

The latest sources are available from Unicon's git repositories and GitHub.
To get the sources from either repo do:

```
git clone https://github.com/uniconproject/unicon.git

```

On Windows systems it is advised to add the `--config core.autocrlf=input` option to the `git` command.
`git` is available on Linux via the standard package managers, for example on a Debian system:

```
sudo apt install git
```
On macOS git is available with Xcode. On Windows you can install and set up git using the instructions:
[here](https://unicon.org/git.html)

For source tarballs and release binaries, see the unicon.org
[download page](https://unicon.org/downloads.html).

Development builds of the latest `master` commit are on the
**[download packages](https://uniconproject.github.io/unicon/downloads/)**
page. That page has the apt, dnf, zypper, and pacman repositories under
`pkgs/`, and the Windows installers.

`unicon` installs the full graphics set. `unicon-nographics` is that set
built without graphics or audio, and without the GUI library or ui/ivib.
The two cannot be installed together. `unicon-runtime` and
`unicon-runtime-nographics` are just the virtual machine, and they
conflict as well. The other packages are the pieces on their own:
translator, compiler, class library, program library, plugins, the GUI
library, ui/ivib, and tools such as uscribe, udb, and iyacc. Windows
ships two complete installers instead of these separate packages.


## Build Instructions

_Prerequisites_
- Gnu/Unix utilities such as shell, make, grep, etc.
- C language compiler that supports C11, such as gcc or clang

The initial configuration is done via a standard GNU autoconf script, run:
```
./configure --help
```
For configuration options help. On Windows:
```
sh configure --help
```

The configuration script allows you to enable or disable features in the Unicon build at compile time.
Some of the features are turned on by default as long as the dependencies are satisfied. Those features
can be turned off by doing `--disable-FEATURE`, for example:
```
./configure --disable-graphics
```
disables all graphics support. On the other hand, some features are disabled by default. Those can
be turned on by doing `--enable-FEATURE`, for example, to enable operator overloading:
```
./configure --enable-ovld
```
Native Unicode string support is also off by default:
```
./configure --enable-unicode
```
One other aspect to consider is that the configure script is opportunistic when it comes to turning on features.
Features that are enabled by default will be disabled automatically if they are missing dependencies. If you want
to change the behavior to make the configure script stop with an error instead of skipping a feature when its
dependencies are missing, just enable that feature explicitly. For example, if you want to enable https/ssl, do:
```
./configure --enable-ssl
```
If openssl development library is not present on the system, the configure script will stop with an error message:
```
configure: error: "ssl requires libssl-dev or equivalent"
```

Profile-guided optimization of the interpreter is off by default. With gcc,
```
./configure --enable-pgo
```
makes `make` build an instrumented `iconx`, run the test suite (`make Test`) to
train it, and then rebuild `iconx` with the collected profile. The build takes
longer, since `iconx` is compiled three times and the tests are run once. The
profile is kept in `pgo-profile` in the build directory and `make clean` removes it.

### Building outside the source tree

To keep the source tree clean, run configure from another directory and build there:
```
mkdir build
cd build
../configure
make
```
Everything the build writes stays in that directory, `bin` included, and the
usual targets (`make Test`, `make install`, `make htmldoc`, ...) work there.
One source tree can serve several build directories with different configure
options. The source tree itself must not be configured: run `make distclean`
in it first if it is.

The build directory holds only what the build writes: small makefiles that
read the ones in the source tree, objects, ucode, programs and test output.
It has no links to the sources and no copies of them. The programs built
there find the include files and library sources through the source root
that configure records (`unicon -features` shows it as "Sources at"), and the
tests read their expected output and data from the source tree. Installed
programs, from `make install`, a package or the Windows installer, have
their own copies and never show "Sources at". `make -j` and the parallel
test runs work the same way in a build directory, and so does
`make WinInstaller`, which writes the installer to `Output` there.

### SDL graphics

SDL3 and FreeType draw 2D graphics, and 3D through OpenGL. This is the
default on macOS when both are installed, and elsewhere when X11 is missing
(but not on Windows). To select it anyway, use
`./configure --enable-sdl-graphics`. Packages, the macOS disk image,
and the Windows DLL are in [SDL graphics](doc/sdl-graphics.md).

### Sound

`PlayAudio()` needs SDL3 or OpenAL. Either plays WAV files; libopus adds
Opus files, and libogg with libvorbis adds Ogg Vorbis files. Unicon's own
packages and Windows installer play Opus files, except the packages without
graphics, which have no sound. To build Unicon with sound, install:

| System | Packages |
|---|---|
| Debian, Ubuntu | `libopenal-dev libopus-dev libogg-dev libvorbis-dev` |
| Fedora | `openal-soft-devel opus-devel libogg-devel libvorbis-devel` |
| RHEL, Rocky, Oracle Linux | the same as Fedora; some are in the CodeReady Builder repository, as in `dnf --enablerepo=crb install ...` |
| openSUSE | `openal-soft-devel libopus-devel libogg-devel libvorbis-devel` |
| Arch | `openal opus libogg libvorbis` |
| Alpine | `openal-soft-dev opus-dev libogg-dev libvorbis-dev` |
| macOS (Homebrew) | `sdl3 opus` |
| FreeBSD | `sdl3 opus`, or `openal-soft` in place of `sdl3` |
| OpenBSD | `sdl3 opus` |
| NetBSD (pkgsrc) | `openal-soft libopus` |
| Haiku | `devel:libopenal devel:libopus` |
| Android (Termux) | `openal-soft libopus` |
| Windows (MSYS2) | `pkgconf sdl3 opus`, each after `mingw-w64-ucrt-x86_64-` |

`unicon -features` then shows `Audio` and `Opus audio`.

### Linux
Use the package manager in your Linux distribution to get the build utilities and C compiler.
For example, on a Debian system
```
sudo apt install build-essential
```
Optionally, you can install development library dependencies to enable more Unicon features.
Most of these libraries are listed below for common Linux distributions.

Debian/Ubuntu:
```
apt install libgl1-mesa-dev libssl-dev libssh-dev libx11-dev libjpeg-dev libpng-dev
            libxft-dev libxpm-dev libopenal-dev libogg-dev libvorbis-dev libopus-dev unixodbc-dev
	    libfreetype6-dev libharfbuzz-dev
```
Fedora/Centos (Depending on your Centos version, you may need to replace dnf with yum):
```
dnf install libjpeg-turbo-devel libpng-devel libX11-devel mesa-libGL-devel
            freetype-devel harfbuzz-devel openal-soft-devel libogg-devel libvorbis-devel opus-devel
	    openssl-devel libssh-devel unixODBC-devel libXft-devel libXpm-devel
```

`libXft` links antialiased 2D X11 text (`Xft` in `unicon -features`;
fontconfig comes along as an Xft dependency). A window uses it when
its `aa` attribute is `on`, which is the default; antialiased text keeps
the sizes and layout of the classic core X fonts. `aa=off` in a window,
or `UNICON_XFT=off` for a whole program, keeps the core X fonts.
`./configure --without-Xft`
leaves it out of the binary. FreeType rasterizes TrueType/OpenType
fonts for OpenGL graphics and is also used under Xft. See the Fonts
section of the Unicon book (Chapter 7) and UTR 21/22.

`libunwind` (`libunwind-dev`, `libunwind-devel`) is used when configure
finds it: a memory violation outside Unicon code then prints a C stack
that names static functions too.

Go into the Unicon directory and run:
```
./configure
make -j
```
Graphics use X11 by default. `./configure --enable-sdl-graphics` uses SDL3
instead; see [SDL graphics](doc/sdl-graphics.md).
After that you can add `unicon/bin` to the $PATH environment variable or install Unicon instead:
```
make install
```

### macOS
Install Xcode command line tools (or all of Xcode) from the macOS app store.
After that the build steps are the same as those on Linux. To ensure using clang,
explicitly set the compiler as follows:

```
./configure CC=clang CXX=clang++
```
For the graphics facilities of Unicon, install SDL3, FreeType, JPEG, and PNG, for example
with Homebrew:
```
brew install pkg-config sdl3 freetype jpeg-turbo libpng opus
```
configure then builds the native SDL graphics backend, 2D and 3D (through
Apple's OpenGL framework); no X server is needed. SDL3 also plays
[sounds](#sound), and Opus gives the Opus files among them.
Other ways to install SDL3, FreeType, JPEG, and PNG are in
[SDL graphics](doc/sdl-graphics.md).
Without SDL3, configure falls back to X11, which needs the XQuartz package from
https://www.xquartz.org/. `./configure --disable-sdl-graphics` asks for X11
even when SDL3 is installed.
For native SSH/SFTP support, install libssh (for example `brew install libssh`).

### *BSD
Install build dependencies. Make sure to use GNU `gmake` when building.
```
pkg install -y -f autoconf gmake lang/gcc git libssh
```
See [Sound](#sound) for what `PlayAudio()` needs.

Configure, make, and optionally install unicon:
```
./configure
gmake -j
gmake install
```

### Android
Android's C library (bionic) provides the POSIX interfaces that Unicon
uses, so Unicon is built there with the same steps as on Linux, in a
Linux-like environment such as Termux.

Building Unicon without POSIX is not supported. The runtime has a
`NoPosixFns` symbol meant to leave out the POSIX facilities, but it is
not a configure option, and a build with it defined does not compile.

### Windows
There are two possibilities depending on the choice of the C runtime library.  You can choose
the legacy Microsoft Visual C++ Runtime (MSVCRT), which runs on all versions of Windows, or the
newer Universal C Runtime (UCRT64), which is used by Visual Studio but is only available by default
on Windows 10 and newer. Starting from version 13.3, binary distributions of Unicon for Windows
will be built with UCRT64. See msys2 [environments](https://www.msys2.org/docs/environments/)
for more details about available environments and their C Library options.

#### 1. UCRT64:

- Download and run the installer from https://www.msys2.org/. At the time of writing it is called
  `msys2-x86_64-20230127.exe` but it may be updated from that version.

-  Go through the installation process to get a UCRT64 environment.
-  Using the UCRT64 shell, Install tools required for the build:
```
pacman -S --needed base-devel mingw-w64-ucrt-x86_64-toolchain mingw-w64-ucrt-x86_64-diffutils git
```
- Install the optional libraries for a full build (Unicon will build without them but some features
will be absent).
```
pacman -S mingw-w64-ucrt-x86_64-openssl mingw-w64-ucrt-x86_64-libssh mingw-w64-ucrt-x86_64-libpng mingw-w64-ucrt-x86_64-libjpeg-turbo mingw-w64-ucrt-x86_64-pkgconf mingw-w64-ucrt-x86_64-sdl3 mingw-w64-ucrt-x86_64-opus
```

- Clone the Unicon repository:
```
git clone --config core.autocrlf=input https://github.com/uniconproject/unicon
```
  The option `--config core.autocrlf=input` avoids problems with different conventions
  for the end of line character.

-  Configure Unicon:
```
./configure --build=x86_64-w64-mingw32
```
The option `x86_64-w64-mingw32` ensures the build is 64-bit. After the script finishes do:
```
make
```
Note that, although the build environment is UCRT64, the resulting Unicon binaries may also be
run from the standard Windows command line `cmd` terminal.

Graphics use the native Windows backend by default. To use SDL3 instead, see
[SDL graphics](doc/sdl-graphics.md).

#### 2. MSVCRT (Legacy):

- Download and run [mingw-get-setup.exe](https://sourceforge.net/projects/mingw/files/Installer/)

   Go through the install process and use it to install only msys-base. This will give you an MSYS (not MSYS2)
   environment with all the needed Linux/gnu utils.

- Get MinGW64 compiler suite, [TDM package](https://jmeubank.github.io/tdm-gcc/) is known to work with Unicon.
Most recent package is [9.2.0](https://jmeubank.github.io/tdm-gcc/articles/2020-03/9.2.0-release)

Note that you may be missing the tool "make". TDM MinGW comes with a "make" that is named mingw32-make.exe.
That file can be found under the installation directory of MinGW64 inside the bin directory.
Create a copy of that file and name it "make.exe" before continuing.

- Clone the Unicon repository (same steps as UCRT64 above).

After that you can use the standard Windows command line `cmd` terminal to build Unicon.
```
sh configure
```
or
```
make WUnicon64
```
Which is a shortcut for running:
```
sh configure --build=x86_64-w64-mingw32
```
The option `x86_64-w64-mingw32` ensures the build is 64-bit. After the script finishes do:
```
make
```


## Contributing

See **[CONTRIBUTING.md](CONTRIBUTING.md)** for reporting issues, pull requests, and **developer builds** (compiler sanitizers, GDB, `ASAN_OPTIONS`, etc.).


## Help

- **GitHub:** [Issues](https://github.com/uniconproject/unicon/issues) for bugs and feature requests.
- **Email:** [jeffery@unicon.org](mailto:jeffery@unicon.org) for other questions and comments.
