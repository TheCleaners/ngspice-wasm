#!/bin/sh
# test.sh — run each circuit in test/ through the native ngspice and the
# WebAssembly one (under Node) and compare the lines they print that start
# with "result:". They must be there, and they must be the same.
#
#   ./test.sh [OUT]      OUT as given to build.sh (default dist)
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
NATIVE=${BUILD:-$HERE/build}/native/inst/bin/ngspice
export NGSPICE_WASM="${1:-$HERE/dist}/ngspice.mjs"
cd "$HERE/test" || exit 2
pass=0 fail=0
for c in *.cir; do
  native=$("$NATIVE" -b "$c" 2>&1 | grep '^result:')
  wasm=$(node "$HERE/run.mjs" -b "$c" 2>&1 | grep '^result:')
  if [ -n "$native" ] && [ "$native" = "$wasm" ]; then
    pass=$((pass + 1)); echo "  ok    $c: ${native#result: }"
  else
    fail=$((fail + 1)); printf '  FAIL  %s\n    native: %s\n    wasm:   %s\n' "$c" "$native" "$wasm"
  fi
done
echo "  $pass passed, $fail failed"
[ "$fail" -eq 0 ]
