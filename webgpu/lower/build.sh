#!/bin/sh
set -eu

if [ "${FOTONE_LOWER_CC:-}" ]; then
    for arg do
        if [ "$arg" = -c ]; then
            exec $FOTONE_LOWER_CC -O2 "$@"
        fi
    done
    exec $FOTONE_LOWER_CC -static -O2 "$@"
fi

: "${CC:=cc}"
FOTONE_LOWER_CC="$CC" FOUNDATION_C_COMPILER="$0" \
    exec "$1" build "$2" -o "$3" --backend "${FOUNDATION_BACKEND:-c}"
