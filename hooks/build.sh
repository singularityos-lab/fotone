#!/bin/sh
set -eu

if [ "${FOTONE_HOOKS_CC:-}" ]; then
    exec $FOTONE_HOOKS_CC -O2 "$@"
fi

: "${CC:=cc}"
FOTONE_HOOKS_CC="$CC" FOUNDATION_C_COMPILER="$0" \
    exec "$1" build-library "$2" -o "$3" --kind static --pic --backend c
