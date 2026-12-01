#!/bin/sh
set -eu

if [ "${FOTONE_PERF_CC:-}" ]; then
    for arg do
        if [ "$arg" = -c ]; then
            exec $FOTONE_PERF_CC $FOTONE_PERF_FLAGS -I"$FOTONE_PERF_INC" "$@"
        fi
    done
    exec $FOTONE_PERF_CC $FOTONE_PERF_FLAGS -I"$FOTONE_PERF_INC" "$@" $FOTONE_PERF_LIBS
fi

foundation=$1
project=$2
output=$3
mode=$4
: "${CC:=cc}"
: "${PKG_CONFIG:=pkg-config}"
FOTONE_PERF_INC="$output.includes"
mkdir -p "$FOTONE_PERF_INC"
header="$FOTONE_PERF_INC/pages.h"
trap 'rm -- "$header"; rmdir -- "$FOTONE_PERF_INC"' EXIT
{
    for name in js scroll dom; do
        printf 'static const char %s_html[] = {\n' "$name"
        od -An -v -t u1 "$project/../$name.html" | awk '{for (i=1; i<=NF; i++) printf "%s,", $i; print ""}'
        printf '};\n'
    done
    printf '%s\n' 'static const struct { const char *data; size_t length; } pages[] = {'
    for name in js scroll dom; do
        printf '    { %s_html, sizeof %s_html },\n' "$name" "$name"
    done
    printf '%s\n' '};'
} > "$header"

FOTONE_PERF_CC="$CC"
FOTONE_PERF_FLAGS="-O2 $("$PKG_CONFIG" --cflags glib-2.0)"
FOTONE_PERF_LIBS=$("$PKG_CONFIG" --libs glib-2.0)
export FOTONE_PERF_CC FOTONE_PERF_FLAGS FOTONE_PERF_LIBS FOTONE_PERF_INC
export FOUNDATION_C_COMPILER="$0"

if [ "$mode" = test ]; then
    "$foundation" test "$project" --backend c
    touch "$output"
else
    "$foundation" build "$project" -o "$output" --backend c
fi
