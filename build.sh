#!/bin/sh
# build.sh — build ngspice for the browser (WebAssembly, with XSPICE's code
# models linked in), and a native ngspice from the same release to compare it
# with:
#
#   ./build.sh [OUT]       build what's missing; the WebAssembly goes in OUT
#                          (default dist): ngspice.mjs, ngspice.wasm and the
#                          license files; the native one in build/native/inst
#   ./build.sh clean       remove everything it built
#
# BUILD (default ./build) is where sources and objects go. Both builds come
# from one pinned, checksummed ngspice release.
#
# XSPICE's code models (gates, flip-flops, bridges) are shared libraries that
# ngspice loads with dlopen, which a browser can't do; the WebAssembly build
# links them in instead. patches/ holds the one change to ngspice this needs,
# and cm-static.py writes the table of linked-in models from the native
# build's generated sources.
#
# Toolchain: a C compiler for the native build, and Emscripten from an emsdk
# install (EMSDK, default /opt/emsdk), at the version pinned below.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)

NGSPICE_VERSION=47
NGSPICE_SHA256=894e649651f1838a14095e5a5439e7d3aa63e87ede14d283173fda4fcdef675f
EMSDK_VERSION=7.0.1
EMSDK=${EMSDK:-/opt/emsdk}
# The code-model libraries spinit loads, linked in: all but table (table2D,
# table3D), which is GPL-licensed, unlike the rest of ngspice, and which no
# listing uses. spinit is embedded without its line.
CM_LIBS="analog digital spice2poly tlines xtradev xtraevt"

if [ "${1:-}" = clean ]; then rm -rf "${BUILD:-$HERE/build}" "$HERE/dist"; exit 0; fi
B=$(mkdir -p "${BUILD:-$HERE/build}" && cd "${BUILD:-$HERE/build}" && pwd)
SRC=$B/ngspice-$NGSPICE_VERSION
OUTWEB=$(mkdir -p "${1:-$HERE/dist}" && cd "${1:-$HERE/dist}" && pwd)
JOBS=$(nproc 2>/dev/null || echo 4)

# 1. Sources: fetch once, refuse a checksum mismatch, patch.
if [ ! -d "$SRC" ]; then
  mkdir -p "$B/dl"
  tarball=$B/dl/ngspice-$NGSPICE_VERSION.tar.gz
  [ -f "$tarball" ] || curl -fsSL -o "$tarball" \
    "https://sourceforge.net/projects/ngspice/files/ng-spice-rework/$NGSPICE_VERSION/ngspice-$NGSPICE_VERSION.tar.gz/download"
  echo "$NGSPICE_SHA256  $tarball" | sha256sum -c --quiet - ||
    { echo "build.sh: checksum mismatch for $tarball" >&2; rm -f "$tarball"; exit 1; }
  tar -xzf "$tarball" -C "$B"
  for p in "$HERE"/patches/*.patch; do patch -s -d "$SRC" -p1 < "$p"; done
fi

# ngspice records its build date (shown by `version`): make it the release's
# own date, so that the same sources build the same program, whenever and
# wherever (with the source paths mapped below).
SOURCE_DATE_EPOCH=${SOURCE_DATE_EPOCH:-$(date -r "$SRC/configure" +%s)}
export SOURCE_DATE_EPOCH

# 2. Native reference build, which also generates the code models' C sources
# (with its cmpp, a build tool that has to run on this machine).
if [ ! -x "$B/native/inst/bin/ngspice" ]; then
  mkdir -p "$B/native"
  (cd "$B/native" &&
   "$SRC/configure" --with-x=no --with-readline=no --enable-xspice --disable-debug --prefix="$B/native/inst" >configure.log 2>&1 &&
   make -j"$JOBS" >make.log 2>&1 && make install >install.log 2>&1) ||
    { echo "build.sh: native build failed, see $B/native/*.log" >&2; exit 1; }
fi

# 3. WebAssembly build.
EMCC=$EMSDK/upstream/emscripten/emcc
export EM_CONFIG="$EMSDK/.emscripten"
[ -x "$EMCC" ] || { echo "build.sh: no emcc in $EMSDK" >&2; exit 1; }
have=$("$EMCC" --version | sed -n '1s/.* \([0-9][0-9.]*\) (.*/\1/p')
# This version or later; the container (Dockerfile) pins exactly this one,
# for builds that come out byte for byte the same.
[ -n "$have" ] && [ "$(printf '%s\n%s\n' "$EMSDK_VERSION" "$have" | sort -V | head -1)" = "$EMSDK_VERSION" ] ||
  { echo "build.sh: need emsdk $EMSDK_VERSION or later, found ${have:-none}" >&2; exit 1; }
W=$B/wasm
# Source paths (in assert messages) are written as /ngspice/..., not as
# wherever the build ran: the same sources give the same WebAssembly anywhere.
CFLAGS_WASM="-O2 -DNG_STATIC_CODEMODELS -ffile-prefix-map=$B=/ngspice"

# 3a. The simulator's libraries. Same options as the native build, less what
# a browser can't do: OpenMP threads, OSDI and Verilog/VHDL co-simulation
# (dlopen), readline, FFTW (ngspice's own FFT is used instead). The code-model
# and Verilog directories, which build shared libraries, are replaced by stubs.
if [ ! -f "$W/src/ngspice-main.o" ]; then
  mkdir -p "$W"
  (cd "$W" &&
   CFLAGS="$CFLAGS_WASM" "$EMSDK/upstream/emscripten/emconfigure" "$SRC/configure" \
     --host=wasm32-unknown-emscripten --disable-shared --enable-static \
     --with-x=no --with-readline=no --disable-openmp --disable-osdi --with-fftw3=no \
     --disable-debug ac_cv_func_malloc_0_nonnull=yes ac_cv_func_realloc_0_nonnull=yes \
     >configure.log 2>&1) ||
    { echo "build.sh: configure failed, see $W/configure.log" >&2; exit 1; }
  for d in xspice/icm xspice/verilog; do
    printf '# WebAssembly build: not built (build.sh)\nall install clean distclean check:\n\t@:\n' \
      >"$W/src/$d/GNUmakefile"
  done
  # The last step, linking the program, fails without the code models; this
  # script links it itself, below.
  (cd "$W" && "$EMSDK/upstream/emscripten/emmake" make -j"$JOBS" CFLAGS="$CFLAGS_WASM" >make.log 2>&1) || true
  [ -f "$W/src/ngspice-main.o" ] && [ -f "$W/src/maths/dense/.libs/libdense.a" ] ||
    { echo "build.sh: WebAssembly build failed, see $W/make.log" >&2; exit 1; }
fi

# 3b. The code models, compiled from the native build's generated sources.
ICM=$B/native/src/xspice/icm
CMO=$W/cm
if [ ! -f "$CMO/cm_static.o" ] || [ "$HERE/cm-static.py" -nt "$CMO/cm_static.o" ] ||
   [ "$(cat "$CMO/libs" 2>/dev/null)" != "$CM_LIBS" ]; then
  rm -rf "$CMO"; mkdir -p "$CMO"
  inc="-I$W/src/include -I$SRC/src/include -I$SRC/src/xspice/tlines"
  for lib in $CM_LIBS; do
    for m in $(grep -v -E '^\s*(#|$)' "$SRC/src/xspice/icm/$lib/modpath.lst"); do
      [ "$m" = d_cosim ] && continue
      for f in cfunc ifspec; do
        # shellcheck disable=SC2086
        "$EMCC" $CFLAGS_WASM -std=gnu11 $inc -I"$ICM/$lib" -I"$SRC/src/xspice/icm/$lib" \
          -I"$SRC/src/xspice/icm/$lib/$m" -c "$ICM/$lib/$m/$f.c" -o "$CMO/$lib-$m-$f.o"
      done
    done
    for u in $(grep -v -E '^\s*(#|$)' "$SRC/src/xspice/icm/$lib/udnpath.lst" 2>/dev/null); do
      # shellcheck disable=SC2086
      "$EMCC" $CFLAGS_WASM -std=gnu11 $inc -c "$SRC/src/xspice/icm/$lib/$u/udnfunc.c" -o "$CMO/$lib-$u-udnfunc.o"
    done
  done
  for f in tline_common msline_common; do
    # shellcheck disable=SC2086
    "$EMCC" $CFLAGS_WASM -std=gnu11 $inc -c "$SRC/src/xspice/tlines/$f.c" -o "$CMO/$f.o"
  done
  # shellcheck disable=SC2086
  python3 -I "$HERE/cm-static.py" "$ICM" "$SRC/src/xspice/icm/dlmain.c" $CM_LIBS >"$CMO/cm_static.c"
  # shellcheck disable=SC2086
  "$EMCC" $CFLAGS_WASM $inc -c "$CMO/cm_static.c" -o "$CMO/cm_static.o"
  echo "$CM_LIBS" >"$CMO/libs"
fi

# 3c. Link. em++, as one device model (HICUM2) is C++. The program runs as
# `ngspice -b circuit.cir` through callMain, once per instance; spinit, the
# start-up script that loads the code models, is embedded where ngspice looks,
# and so is a fixed /proc/meminfo (2 GiB, WebAssembly's memory here), which
# ngspice reads for its memory report and complains of on every step without.
if [ ! -f "$OUTWEB/ngspice.wasm" ] || [ "$CMO/cm_static.o" -nt "$OUTWEB/ngspice.wasm" ] ||
   [ "$HERE/meminfo" -nt "$OUTWEB/ngspice.wasm" ] ||
   [ "$0" -nt "$OUTWEB/ngspice.wasm" ]; then
  mkdir -p "$OUTWEB"
  grep -v 'codemodel .*/table\.cm' "$W/src/spinit" >"$W/spinit"
  libs=$(sed -n 's/.*ngspice-ngspice\.o spicelib\/devices\/dev\.o \(.*\.a\) -L.*/\1/p' "$W/make.log" | tail -1)
  [ -n "$libs" ] || { echo "build.sh: couldn't find the link line in $W/make.log" >&2; exit 1; }
  # shellcheck disable=SC2086
  (cd "$W/src" && "$EMSDK/upstream/emscripten/em++" -O2 \
     ngspice-main.o ngspice-conf.o ngspice-ngspice.o spicelib/devices/dev.o $libs "$CMO"/*.o \
     -sMODULARIZE -sEXPORT_ES6 -sEXPORT_NAME=createNgspice \
     -sENVIRONMENT=web,worker,node -sINVOKE_RUN=0 -sEXIT_RUNTIME=1 \
     -sALLOW_MEMORY_GROWTH -sSTACK_SIZE=8MB -sEXPORTED_RUNTIME_METHODS=callMain,FS \
     --embed-file "$W/spinit@/usr/local/share/ngspice/scripts/spinit" \
     --embed-file "$HERE/meminfo@/proc/meminfo" \
     -o "$OUTWEB/ngspice.mjs")
fi

# 4. License notices travel with the binary they cover: ngspice's COPYING,
# which gives its licenses (Modified BSD for most of it; public domain for
# XSPICE; LGPL v2 for KLU and numparam, linked in here: their source is the
# release this script fetches, and this repository rebuilds it), and
# Emscripten's (MIT or NCSA), whose runtime code is part of ngspice.mjs.
cp "$SRC/COPYING" "$OUTWEB/LICENSE-ngspice.txt"
cp "$EMSDK/upstream/emscripten/LICENSE" "$OUTWEB/LICENSE-emscripten.txt"

for f in "$B/native/inst/bin/ngspice" "$OUTWEB/ngspice.mjs" "$OUTWEB/ngspice.wasm"; do
  printf '  built %8s %s\n' "$(wc -c <"$f")" "$f"
done
