#!/bin/sh
# Ning. Host-only executable; never links/loads an iOS library.
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/../.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
python3 "$HERE/make_expected.py" "$TMP/expected.h"
${CC:-clang} -std=c11 -O2 -ffp-contract=off -Wall -Wextra -Werror \
  -I"$ROOT/backend" -I"$TMP" "$ROOT/backend/LF27BeamProtocol.c" \
  "$ROOT/backend/LF27BackendCore.c" "$HERE/test_backend.c" -lm -o "$TMP/test_backend"
"$TMP/test_backend"
