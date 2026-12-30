# Generate a static HTML heading in InsiLang

Give `page.insi` an invocation record and it writes a complete 128-byte HTML document.
The source owns the layout and computes the heading from the separate data. The shell
joins the source, frame separator, and records. No host template, runtime model,
script, or external asset is needed.

The heading accepts exactly eight printable ASCII bytes. Each character
is emitted as a fixed-width decimal HTML reference, such as `&#00060;` for
`<`. This deliberately encodes *all* heading characters. HTML reads
the data once as text: punctuation and entity-looking strings do not become
tags or a second character reference. Do not use this text-only rule as an
escape function for attributes, URLs, scripts, or CSS.

Run from the repository root on Linux x86-64 with GNU coreutils. The recipe
uses the digest-pinned [experimental byte emitter](../../bootstrap/bytes/README.md),
not `insi run`. The output files are disposable.

```sh
(
    set -eu
    export LC_ALL=C
    umask 077
    test "$(uname -s)" = Linux
    test "$(uname -m)" = x86_64
    work=$(mktemp -d)
    trap 'rm -f -- "$work/seed" "$work/before.html" "$work/after.html"; rmdir -- "$work"' 0
    tr 'a-f' 'A-F' < bootstrap/bytes/linux-x86_64.hex |
        basenc --base16 --decode > "$work/seed"
    if ! printf '%s  %s\n' \
        'd2716b2e8394d7857a763152f4f8bf71a25f92595384bc5de8039f6291bcff8a' "$work/seed" |
        sha256sum --check --status; then
        printf '%s\n' 'InsiLang byte emitter checksum did not match.' >&2
        exit 1
    fi
    chmod 700 "$work/seed"
    example=examples/static_heading
    emit() {
        { cat "$example/page.insi"; printf '%s\n' '%%'; cat "$example/$1.records"; } |
            timeout --signal=TERM --kill-after=.2s 2s "$work/seed"
    }
    emit punctuation > "$work/before.html"
    emit alternate > "$work/after.html"
    printf '%s  %s\n' '7d662e0aee1264ea371e29033b834240274bb0ff52dcb91cd87626be5235f87f' "$work/before.html" \
        'e87a74105334596f81a5a1e6a83b5db599efccf123a55ee02d109101ba37665d' "$work/after.html" |
        sha256sum --check
    test "$(wc -c < "$work/before.html")" -eq 128
    test "$(wc -c < "$work/after.html")" -eq 128
    cat "$work/before.html"
)
```

The first heading is `A&B<>"'!`; the second is `HiWorld!`. The eight heading
records carry the same eight-byte view and select successive positions.
The other eight records emit fixed layout words. To try another heading,
replace the heading views with the same eight printable bytes encoded in
`hex"..."` form, keeping the indices `0` through `7`. A wrong length or
a non-printable character rejects the whole batch without emitting HTML.

An independent offline HTML parser verified the heading and the fixed
tag structure, including all 95 printable ASCII values in all eight
positions. This is an example of static document generation, not a web
server, browser compatibility test, Unicode renderer, or full template engine.
