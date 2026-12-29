#!/bin/sh
set -eu

compiler=$1
project=$2
gtk=$3
output=$4
: "${CC:=cc}"
: "${PKG_CONFIG:=pkg-config}"

case "$gtk" in
    gtk4) version=4; symbols=webkitgtk-6.0.syms ;;
    gtk+-3.0) version=3; symbols=webkit2gtk-4.1.syms ;;
    *) exit 2 ;;
esac

package="$output.package"
mkdir -p "$package/src"
cp "$project/foundation.package" "$project/foundation.lock" "$package"
cp "$project/src/"*.fn "$package/src"
cp "$project/gtk$version.fn" "$package/src/platform.fn"
{
    printf '%s\n' 'package fotone.compat' '' 'fn inventory() *const u8 {'
    printf '%s\n' '    // SAFETY: the symbol list is a terminated static string.'
    printf '%s\n' '    unsafe {'
    printf '%s\n' '        // fcs:ignore FCS1001 Generated symbol inventory.'
    printf '%s' '        return cString("'
    LC_ALL=C awk '
        /^[a-zA-Z0-9_]+$/ { printf "%s\\n", $0; next }
        { exit 1 }
    ' "$project/$symbols"
    printf '%s\n' '")' '    }' '}' ''
    printf 'fn namingLines() u64 { %s }\n' "$(wc -l < "$project/$symbols")"
} > "$package/src/inventory.fn"

FOTONE_NATIVE_CC="$CC"
FOTONE_NATIVE_CFLAGS_AFTER="-Wno-overlength-strings $("$PKG_CONFIG" --libs "$gtk") -ldl"
FOUNDATION_C_COMPILER="$(dirname "$0")/../tools/foundation-library.sh"
export FOUNDATION_C_COMPILER FOTONE_NATIVE_CC FOTONE_NATIVE_CFLAGS_AFTER
"$compiler" build "$package" -o "$output" --backend "${FOUNDATION_BACKEND:-c}"
