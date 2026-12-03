#!/bin/sh
set -eu

compiler=$1
host=$2
translator=$3
widevine=$4
files=$5
extension=$6
architecture=$7
output=$8
case "$architecture" in
    x86_64) arm64=false ;;
    aarch64) arm64=true ;;
    *)
        printf '%s\n' "No Widevine module for $architecture" >&2
        exit 1
        ;;
esac
package="$output/package"
mkdir -p "$package/src"
cat > "$package/foundation.package" <<'MANIFEST'
format foundation.package/v1
name fotone.devtools.assets
version 0.1.0
language 1
source src
native_library c
native_name fotone_devtools_assets
MANIFEST

literal() {
    LC_ALL=C od -An -v -tu1 "$1" > "$package/bytes"
    LC_ALL=C awk '
        {
            for (i = 1; i <= NF; i++) {
                byte = $i + 0
                if (byte == 34 || byte == 92) printf "\\%c", byte
                else if (byte == 10) printf "%s", "\\n"
                else if (byte == 13) printf "%s", "\\r"
                else if (byte == 9) printf "%s", "\\t"
                else if (byte == 0) printf "%s", "\\0"
                else printf "%c", byte
            }
        }' "$package/bytes"
}

{
    printf '%s\n' 'package fotone.devtools.assets' ''
    printf '%s\n' 'extern c fn BuiltinScript(translator bool) *const u8' \
        'as fotone_devtools_builtin_script {' \
        '    // SAFETY: the asset is a static, terminated byte sequence.' '    unsafe {'
    printf '%s' '        if translator { return cString("'
    literal "$translator"
    printf '%s\n' '") }'
    printf '%s' '        return cString("'
    literal "$host"
    printf '%s\n' '")' '    }' '}' ''
    for asset in widevine files extension; do
        case "$asset" in
            widevine) source=$widevine ;;
            files) source=$files ;;
            extension) source=$extension ;;
        esac
        printf '%s\n' "extern c fn Embedded_${asset}() *const u8" \
            "as fotone_embedded_${asset} {" \
            '    // SAFETY: the asset is a static, terminated byte sequence.'
        printf '%s' '    unsafe { return cString("'
        literal "$source"
        printf '%s\n' '") }' '}' ''
    done
    cat <<'ASSETS'
extern c fn EmbeddedPrint() *const u8 as fotone_embedded_print {
    // SAFETY: the asset is a static, terminated byte sequence.
    unsafe { return cString("window.print = function () { window.webkit.messageHandlers.fotonePrint.postMessage(0); };") }
}

extern c fn EmbeddedMaterial() *const u8 as fotone_embedded_material {
    // SAFETY: the asset is a static, terminated byte sequence.
    unsafe { return cString("(document.querySelector('meta[name=\"sinty-material\"]') || {}).content || ''") }
}

ASSETS
    printf '%s\n' 'extern c fn IsArm64() bool as fotone_widevine_is_arm64 {'
    printf '    %s\n' "$arm64"
    printf '%s\n' '}'
} > "$package/src/assets.fn"

unlink "$package/bytes"
"$compiler" package resolve "$package"
FOTONE_NATIVE_CFLAGS_AFTER=-Wno-overlength-strings \
    exec "$(dirname "$0")/foundation-library.sh" "$compiler" "$package" "$output"
