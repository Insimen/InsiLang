#!/usr/bin/env bash
# Run against a verified portable native or WASI compiler.
set -euo pipefail
export LC_ALL=C
umask 077
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
case $# in
    1) compiler=("$1"); runner=;;
    2) compiler=("$1" "$2"); runner=$1;;
    *) exit 2;;
esac
run() {
    if [[ -n $runner ]]; then "$runner" "$work/lsp"; else "$work/lsp"; fi
}
cat "$root/stdlib/native/io.insi" "$root/stdlib/native/utf8.insi" \
    "$root/stdlib/editor/lsp-frame.insi" "$root/compiler/tests/lsp-frame.insi" \
    | "${compiler[@]}" > "$work/lsp"
chmod 700 "$work/lsp"
case_frame() {
    printf '%b' "$1" | run | cmp - <(printf '%b\n' "$2")
}
# Both header orders, casefolding, whitespace, UTF-8 byte count and two frames.
case_frame 'Content-Length: 2\r\n\r\n{}' '21,2,23\n21,2,23'
case_frame 'content-length:\t2 \t\r\n\r\n{}' '23,2,25\n23,2,25'
case_frame 'Content-Length: 4\r\n\r\n\042\303\251\042' '21,4,25\n-2'
case_frame 'Content-Length: 2\r\n\r\n{}Content-Length: 1\r\n\r\n0' '21,2,23\n21,2,23\n21,1,22'
case_frame 'Content-Length: 2\r\n\r\n{}Content-Length: 2\r\n\r\n{' '21,2,23\n21,2,23\n0'
for type in 'Content-Type: application/vscode-jsonrpc; charset=utf-8' 'content-type: APPLICATION/VSCODE-JSONRPC; CHARSET=UTF8'; do
    for header in "$type"$'\r\nContent-Length: 2\r\n\r\n' $'Content-Length: 2\r\n'"$type"$'\r\n\r\n'; do
        n=${#header}
        case_frame "$header{}" "$n,2,$((n+2))\n$n,2,$((n+2))"
    done
done
# Every strict prefix of a valid frame is incomplete, not successful.
frame=$'Content-Length: 2\r\n\r\n{}'
for ((i=0; i<${#frame}; i++)); do
    case_frame "${frame:0:i}" '0\n0'
done
# Malformed headers, unsupported fields/charset, duplicate lengths and bad UTF-8.
for bad in \
    'Content-Length: 0\r\n\r\n' \
    'Content-Length: -2\r\n\r\n{}' \
    'Content-Length: 2x\r\n\r\n{}' \
    'Content-Length: \r\n\r\n{}' \
    'Content-Length : 2\r\n\r\n{}' \
    ' Content-Length: 2\r\n\r\n{}' \
    'Content-Length: 2\r\nContent-Length: 2\r\n\r\n{}' \
    'Content-Length: 2\r\nTransfer-Encoding: chunked\r\n\r\n{}' \
    'Content-Length: 2\r\nContent-Type: application/vscode-jsonrpc; charset=ascii\r\n\r\n{}' \
    'Content-Length: 2\r\nContent-Type: application/vscode-jsonrpc; charset=utf8\r\nContent-Type: application/vscode-jsonrpc; charset=utf8\r\n\r\n{}' \
    'Content-Length: 2\n\n{}' \
    'Content-Length: 2\rX\r\n{}' \
    'Content-Length: 2\000\r\n\r\n{}' \
    'Content-Length: 2\r\n\r\n\300\200' \
    'Content-Length: 2\r\n\r\n\342\202' \
    '\r\n'; do
    case_frame "$bad" '-1\n-1'
done
case_frame 'Content-Length: 64513\r\n\r\n' '-2\n-2'
case_frame 'Content-Length: 99999999999999999999999\r\n\r\n' '-2\n-2'
case_frame 'Content-Length: 3\r\n\r\n' '0\n-2'
# Exact header bound and maximal body; no copies, no unbounded allocation.
# Build the exact 1024-byte header directly.
{ printf 'Content-Length: '; printf '%01004d' 2; printf '\r\n\r\n{}'; } | run | cmp - <(printf '1024,2,1026\n1024,2,1026\n')
{ printf 'Content-Length: '; printf '%01005d' 2; printf '\r\n\r\n{}'; } | run | cmp - <(printf '%s\n' -2 -2)
{ printf 'Content-Length: 64512\r\n\r\n'; head -c 64512 /dev/zero | tr '\0' x; } | run | cmp - <(printf '25,64512,64537\n-2\n')
{ printf 'Content-Length: '; printf '%01004d' 64512; printf '\r\n\r\n'; head -c 64512 /dev/zero | tr '\0' x; } | run | cmp - <(printf '1024,64512,65536\n-2\n')
printf '%s\n' 'PASS: bounded LSP framing, strict prefixes, byte-counted UTF-8, consecutive frames, duplicate/malformed headers and size limits.'
