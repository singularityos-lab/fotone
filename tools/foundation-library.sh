#!/bin/sh
set -eu

if [ "${FOTONE_NATIVE_CC:-}" ]; then
    exec $FOTONE_NATIVE_CC -O2 ${FOTONE_NATIVE_CFLAGS:-} "$@"
fi

: "${CC:=cc}"
FOTONE_NATIVE_CC="$CC" FOUNDATION_C_COMPILER="$0" \
    exec "$1" build-library "$2" -o "$3" --kind static --pic --backend c
