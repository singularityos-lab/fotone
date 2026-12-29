#!/bin/sh
set -eu

compiler=$1
project=$2
output=$3
mode=$4
: "${CC:=cc}"
: "${PKG_CONFIG:=pkg-config}"

FOTONE_NATIVE_CC="$CC"
FOTONE_NATIVE_CFLAGS_AFTER=$("$PKG_CONFIG" --libs libsoup-3.0)
FOUNDATION_C_COMPILER="$(dirname "$0")/../tools/foundation-library.sh"
export FOUNDATION_C_COMPILER FOTONE_NATIVE_CC FOTONE_NATIVE_CFLAGS_AFTER

if [ "$mode" = test ]; then
    "$compiler" test "$project" --backend "${FOUNDATION_BACKEND:-c}"
    touch "$output"
else
    "$compiler" build "$project" -o "$output" --backend "${FOUNDATION_BACKEND:-c}"
fi
