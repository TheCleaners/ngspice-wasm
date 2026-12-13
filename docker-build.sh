#!/bin/sh
# docker-build.sh — run build.sh and test.sh in a container (Dockerfile), so
# that nothing about the machine building it (its paths, its compilers, its
# user) can reach the output:
#
#   ./docker-build.sh [OUT]     the WebAssembly and license files go in OUT
#                               (default dist), owned by you
#
# The repository's files are copied into the container (build/ and dist/
# aside), and built at /work. The ngspice release tarball is fetched there,
# unless build/dl already has it, which is copied in (build.sh checks its
# SHA-256 either way). DOCKER names the command to use (default docker;
# podman works too).
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=$(mkdir -p "${1:-$HERE/dist}" && cd "${1:-$HERE/dist}" && pwd)
DOCKER=${DOCKER:-docker}
IMAGE=ngspice-wasm-build

"$DOCKER" build -q -t "$IMAGE" "$HERE" >/dev/null
"$DOCKER" run --rm -v "$HERE:/repo:ro" -v "$OUT:/out" "$IMAGE" sh -euc '
  tar -C /repo --exclude=./build --exclude=./dist --exclude=./.git -cf - . | tar -C /work -xf -
  if [ -d /repo/build/dl ]; then mkdir -p /work/build/dl && cp /repo/build/dl/*.tar.gz /work/build/dl/ 2>/dev/null || true; fi
  ./build.sh /work/dist
  ./test.sh /work/dist
  cp /work/dist/* /out/
  chown -R '"$(id -u):$(id -g)"' /out
'
