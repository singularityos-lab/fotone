#!/bin/sh
set -eu

if [ "${FOTONE_SANDBOX_CC:-}" ]; then
    for arg do
        if [ "$arg" = -c ]; then
            exec $FOTONE_SANDBOX_CC -O2 -ffunction-sections -fdata-sections "$@"
        fi
    done
    exec $FOTONE_SANDBOX_CC -static -O2 -ffunction-sections -fdata-sections -Wl,--gc-sections "$@"
fi

: "${CC:=cc}"
FOTONE_SANDBOX_CC="$CC" FOUNDATION_C_COMPILER="$0" \
    exec "$1" build "$2" -o "$3" --backend "${FOUNDATION_BACKEND:-c}"
