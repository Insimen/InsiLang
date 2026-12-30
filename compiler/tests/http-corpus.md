# HTTP compatibility corpus

The [generator](http-corpus-generate.insi) emits one raw request per
decimal case number. The [observer](http-corpus-check.insi) parses each
request six times, once with each combination of HTTP or REST and plain,
loopback or external-authority mode. This tests 13,824 parser calls,
including reuse of the parser's scratch area within each invocation.

A successful record contains status, method ID, path, query, trimmed
Host and X values, declared length and body. Length prefixes preserve
binary bytes. An incomplete request records the expected total byte
count alongside status zero. Rejections record only the status.

Across 839,109 fixture bytes the baseline returned 3,318 successes,
48 incomplete results and 10,458 rejections. The rejections include
400, 405, 411, 413, 414, 417 and 431. The digests cover every result
and accepted field value, including order.

| Group | Case numbers | Coverage |
| --- | --- | --- |
| 0–5 | 0–1535 | All 256 byte values in a method, target, header name, header value, host and HTTP version |
| 6 | 1536–1791 | Sixteen widths from 0 to 255, including vector and whitespace boundaries |
| 7 | 1792–2047 | Methods, ports, framing, duplicate fields, request prefixes, target and header limits, and bodies up to the 65,536-byte input limit |
| 8 | 2048–2303 | Controls, high bytes, tab and excluded target characters at each position in two consecutive 16-byte blocks |

The [workflow](../../.github/workflows/http-corpus.yml) checks one digest
per group and another over all generated inputs. The digests represent
the behavior of cb632ac (historical revision cb632ac).
They document compatibility with that version's HTTP subset. They do
not establish compliance with every HTTP requirement.

## Inspect a case

Run in Bash from the repository root on Linux x86-64 with a trusted Git
history. The old and new builds use identical test sources.

```sh
set -euo pipefail
work=$(mktemp -d)
mkdir "$work"/{base,current}
git archive cb632ac -- compiler/seeds stdlib/native stdlib/web | tar -x -C "$work/base"
build_corpus() (
    cd "$1"
    tr a-f A-F < "$2/compiler/seeds/insic-linux-x64.hex" | basenc --base16 --decode > insic-linux-x64
    grep '  insic-linux-x64$' "$2/compiler/seeds/SHA256SUMS" | sha256sum --check
    chmod 700 insic-linux-x64
    cat "$2/stdlib/native/io.insi" "$3/compiler/tests/http-corpus-generate.insi" | ./insic-linux-x64 > generate
    cat "$2/stdlib/native/io.insi" "$2"/stdlib/web/{views,request,response,rest}.insi \
        "$3/compiler/tests/http-corpus-check.insi" | ./insic-linux-x64 > check-message
    chmod 700 generate check-message
)
build_corpus "$work/base" "$work/base" "$PWD"
build_corpus "$work/current" "$PWD" "$PWD"
printf 1810 | "$work/base/generate" > "$work/request"
"$work/base/check-message" < "$work/request" > "$work/expected"
"$work/current/check-message" < "$work/request" | cmp - "$work/expected"
od -c "$work/expected"
```

To regenerate the digests, continue in that shell with the baseline
executables. Inspect any differences before updating a digest.

```sh
cd "$work/base"
: > fixtures
for group in {0..8}; do
    for ((i=256*group; i<256*group+256; i++)); do
        printf %s "$i" | ./generate | tee -a fixtures | ./check-message
    done > "group-$group"
done
sha256sum group-* fixtures
```
