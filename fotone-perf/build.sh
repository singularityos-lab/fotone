#!/bin/sh
set -eu

if [ "${FOTONE_PERF_CC:-}" ]; then
    for arg do
        if [ "$arg" = -c ]; then
            exec $FOTONE_PERF_CC -O2 "$@"
        fi
    done
    exec $FOTONE_PERF_CC -O2 "$@" $FOTONE_PERF_LIBS
fi

foundation=$1
project=$2
output=$3
mode=$4
FOTONE_PERF_CC=${CC:-cc}
FOTONE_PERF_LIBS=$("${PKG_CONFIG:-pkg-config}" --libs glib-2.0)
export FOTONE_PERF_CC FOTONE_PERF_LIBS
export FOUNDATION_C_COMPILER="$0"

stage=$(mktemp -d)
trap 'rm -rf -- "$stage"' EXIT

cp -R "$project/foundation.package" "$project/foundation.lock" "$project/src" "$project/tests" "$stage/"
{
    printf '%s\n\n' 'package fotone.perf'
    printf '%s\n' 'fn getPage(index usize) String {'
    printf '%s\n' '    if index == 0 return jsPage()' \
        '    if index == 1 return scrollPage()' '    domPage()' '}'
    for name in js scroll dom; do
        printf 'fn %sPage() String {\n' "$name"
        LC_ALL=C od -An -v -t u1 "$project/$name.html" | LC_ALL=C awk '
            BEGIN { printf "    \"" }
            {
                for (i = 1; i <= NF; i++) {
                    if (bytes > 0 && bytes % 32 == 0) printf "\" +\n        \""
                    if ($i == 10) printf "\\n"
                    else if ($i == 13) printf "\\r"
                    else if ($i == 9) printf "\\t"
                    else if ($i == 34 || $i == 92) printf "\\%c", $i
                    else printf "%c", $i
                    bytes++
                }
            }
            END { print "\"" }
        '
        printf '}\n\n'
    done
} > "$stage/src/pages.fn"

if [ "$mode" = lint ]; then
    "$foundation" lint "$stage" --profile strict
elif [ "$mode" = test ]; then
    "$foundation" test "$stage" --backend "${FOUNDATION_BACKEND:-c}"
    touch "$output"
else
    "$foundation" build "$stage" -o "$output" --backend "${FOUNDATION_BACKEND:-c}"
fi
