#!/bin/sh
set -eu

names=$1
project=$2
output=$3

[ -f "$names" ] || {
    printf '%s\n' "gtk-flavour: $names is missing" >&2
    exit 1
}
headers=$(dirname "$names")/headers.tsv
[ -f "$headers" ] || headers=/dev/null

mkdir -p "$output"
cp -R "$project/." "$output"
find "$output" -type f \( -name '*.fn' -o -name '*.c' -o -name '*.h' \) |
LC_ALL=C awk -v names="$names" -v headers="$headers" '
BEGIN {
    while ((getline line < names) > 0) {
        if (line ~ /^#define[ \t]/) {
            split(line, part, /[ \t]+/)
            old = part[2]
            new = part[3]
        } else {
            split(line, part, "\t")
            old = part[1]
            new = part[2]
        }
        if (new !~ /^_*(sit_|Sit|SIT_)/) continue
        level = rank(old)
        if (level < 0) continue
        if (!(new in gtk) || level < order[new]) {
            gtk[new] = old
            order[new] = level
            delete clash[new]
        } else if (level == order[new] && gtk[new] != old) {
            clash[new] = 1
        }
    }
    while ((getline line < headers) > 0) {
        split(line, part, "\t")
        header[part[2]] = part[1]
    }
    failed = 0
    while ((getline file) > 0) {
        text = ""
        while ((getline line < file) > 0) text = text translate(line, file) "\n"
        close(file)
        printf "%s", text > file
        close(file)
    }
    exit failed
}

function rank(name) {
    if (name ~ /^_*(gtk_|Gtk|GTK_)/) return 0
    if (name ~ /^_*(gdk_|Gdk|GDK_)/) return 1
    if (name ~ /^_*(gsk_|Gsk|GSK_)/) return 2
    return -1
}

function include(path,    sub_dir, base) {
    if (path in header) return header[path]
    if (path !~ /^sit\//) return path
    if (match(path, /[^\/]+$/) == 0) return path
    sub_dir = substr(path, 5, RSTART - 5)
    base = substr(path, RSTART)
    if (base !~ /^sit/) return path
    return "gtk/" sub_dir "gtk" substr(base, 4)
}

function translate(line, file,    out, token, head, start, size, path) {
    if (match(line, /^[ \t]*#[ \t]*include[ \t]*[<"][^>"]+[>"]/)) {
        head = substr(line, 1, RLENGTH)
        match(head, /[<"][^>"]+[>"]/)
        start = RSTART
        size = RLENGTH
        path = include(substr(head, start + 1, size - 2))
        line = substr(head, 1, start) path substr(line, start + size - 1)
    }
    gsub(/"sit1"/, "\"gtk40\"", line)
    out = ""
    while (match(line, /[A-Za-z_][A-Za-z0-9_]*/)) {
        token = substr(line, RSTART, RLENGTH)
        out = out substr(line, 1, RSTART - 1)
        line = substr(line, RSTART + RLENGTH)
        if (token in clash) {
            printf "gtk-flavour: %s: %s has more than one GTK name\n", file, token > "/dev/stderr"
            failed = 1
        } else if (token in gtk) {
            token = gtk[token]
        }
        out = out token
    }
    return out line
}
'
