#!/bin/sh
set -eu

if [ "${FOTONE_NATIVE_CC:-}" ]; then
    if [ "${FOTONE_WEBVIEW_TEST_LIB:-}" ]; then
        exec $FOTONE_NATIVE_CC $(pkg-config --cflags gio-2.0) "$@" \
            ${FOTONE_NATIVE_CFLAGS:-} \
            -L"$FOTONE_WEBVIEW_TEST_LIB" -Wl,-rpath,"$FOTONE_WEBVIEW_TEST_LIB" \
            -lWPEWebKit-2.0 $(pkg-config --libs sit-1 gio-2.0 libsoup-3.0 libsecret-1)
    fi
    exec $FOTONE_NATIVE_CC -O2 ${FOTONE_NATIVE_CFLAGS:-} "$@" ${FOTONE_NATIVE_CFLAGS_AFTER:-}
fi

: "${CC:=cc}"
FOTONE_NATIVE_CC="$CC" FOUNDATION_C_COMPILER="$0" \
    exec "$1" build-library "$2" -o "$3" --kind static --pic --backend "${FOUNDATION_BACKEND:-c}"
