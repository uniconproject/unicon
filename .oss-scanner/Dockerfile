# Build environment for Anthropic's OSS Scanner (https://red.anthropic.com/oss-scanner/).
# The scanner builds this with the repository as the context, so the checkout is copied to /src.
# Network access is available while it builds and removed afterwards.
# The package list is the one Unicon's own CI installs on Debian and Ubuntu, plus what is needed to debug the
# result and to run the graphics facilities without a display.
FROM debian:bookworm
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates build-essential make autotools-dev git python3 gdb \
      libssl-dev libssh-dev zlib1g-dev \
      libx11-dev libxft-dev libxpm-dev libfreetype6-dev libjpeg-dev libpng-dev \
      libgl1-mesa-dev libglu1-mesa-dev \
      libopenal-dev libalut-dev libogg-dev libvorbis-dev unixodbc-dev \
      xvfb xauth openssl \
    && rm -rf /var/lib/apt/lists/*

# scanner contract: the checkout lives inside the image, at /src
COPY . /src
WORKDIR /src

# A copy of the sources for a second, instrumented build (see below), taken before anything is built.
RUN cp -a /src /src-asan

# Build in place, as the maintainers do, with debugging symbols. The build leaves the tools in /src/bin:
# iconx (the virtual machine), icont (translator and linker), unicon (the compiler front end) and the rest.
RUN ./configure --enable-debug && make -j"$(nproc)"
ENV PATH=/src/bin:$PATH

# The second tree, built with AddressSanitizer and UndefinedBehaviorSanitizer, for reproducing memory errors:
# "/src-asan/bin/iconx prog" runs a program built by either tree. A failure here does not fail the image.
# handle_segv=0 covers configure only: a test that faults must exit, or this step waits forever.
# timeout turns that wait into the warning below. The built iconx keeps AddressSanitizer's own handler.
RUN cd /src-asan \
    && (timeout 60m bash -c 'ASAN_OPTIONS=handle_segv=0:halt_on_error=1:detect_leaks=0 ./configure --enable-debug --enable-asan --enable-ubsan && ASAN_OPTIONS=detect_leaks=0 make -j"$(nproc)"' \
        || echo "WARNING: the sanitizer build failed; /src is unaffected")

# Run the regression tests so it is known that the image works, without letting a failing test abort the build.
RUN cd /src/tests && (make Test || echo "WARNING: make Test reported failures")
