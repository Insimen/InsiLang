# Generate a calibrated JSON response in InsiLang

Validate a typed request offline and write a **32-byte JSON object**, including the
final line feed. InsiLang computes both fields and writes the punctuation; the caller
copies the output bytes. This example opens no socket, uses no credentials, and needs
no browser, network, or deployment.

[The example source](reading.insi) uses [pure JSON encoding helpers](../../stdlib/json_ascii.insi).
A request supplies exactly two ASCII tag bytes and an independent signed
integer reading between −10,000 and 10,000. The response contains the
original tag as `t` and the calibrated integer `2 * reading - 6` as
`v`. The formula is synthetic, not a physical calibration claim.

| Request | Parsed object |
| --- | --- |
| Tag `A1`, reading 25 | Tag `A1`, value `44`. |
| Tag bytes `22 5c` (quote and backslash), reading −4 | The same two text characters, value `-14`. |

Every ASCII tag byte is emitted as six characters of a JSON
`\u00hh` escape. This includes NUL, line breaks, backslashes,
quotes, and other ASCII punctuation. Bytes above 127 are rejected;
this is not a UTF-8 decoder. The signed number is space-padded on the
left, never padded with leading zeroes. The resulting JSON parses
as a string and an integer, not host-supplied text or structure.

The reusable helpers work on bounded byte views and signed 16-bit
decimal slots. The example validates the complete public request
before publishing its fixed-shape result. The helper functions are
not a general JSON parser, arbitrary object serializer, HTML escape
function, or an HTTP transport.

## Run the exact offline request and read the body

First verify and unpack `./insi` using [the stock launcher guide](../../bootstrap/launcher/README.md#unpack-and-try-it).
From the repository root on Linux x86-64 with GNU coreutils and awk:

```sh
(
    set -eu
    export LC_ALL=C
    umask 077
    test -x ./insi
    work=$(mktemp -d ./.insi-calibrated-json.XXXXXXXX)
    trap 'rm -rf -- "$work"' 0
    cp -- stdlib/json_ascii.insi examples/calibrated_json/reading.insi \
        examples/calibrated_json/normal.records \
        examples/calibrated_json/punctuation.records "$work/"
    cd "$work"
    ../insi compose json_ascii.insi reading.insi response.insi

    copy_octets() {
        awk '
            NR != 1 { bad = 1; next }
            /^\[[0-9,]+\]$/ {
                count = split(substr($0, 2, length($0) - 2), bytes, ",")
                if (count != 32) bad = 1
                for (i = 1; i <= count; i++) {
                    if (bytes[i] !~ /^[0-9]+$/ || length(bytes[i]) > 3 || bytes[i] + 0 > 127)
                        bad = 1
                }
                next
            }
            { bad = 1 }
            END {
                if (bad || NR != 1 || count != 32) exit 2
                for (i = 1; i <= count; i++) printf "%c", bytes[i]
            }
        ' "$1"
    }

    for example in normal punctuation; do
        ../insi run response.insi "$example.records" "$example.lanes"
        copy_octets "$example.lanes" > "$example.staged"
        test "$(wc -c < "$example.staged")" -eq 32
        ln -T -- "$example.staged" "$example.json"
    done
    printf '%s\n' '{"t":"\u0041\u0031","v":    44}' | cmp - normal.json
    printf '%s\n' '{"t":"\u0022\u005c","v":   -14}' | cmp - punctuation.json
    cat normal.json punctuation.json

    printf '%s\n' 'calibrated_json("A1", 25)' \
        'calibrated_json(hex"805c", -4)' > invalid.records
    rc=0
    ../insi run response.insi invalid.records invalid.lanes 2> invalid.err || rc=$?
    test "$rc" -eq 2 && test ! -e invalid.lanes
    grep -Fx 'Invocation record 2: JSON tags must contain only ASCII bytes.' invalid.err
)
```

The supported caller contract here is **one request per run**. The
ordinary shared frame, view, vector and work limits remain in force;
two valid requests may exceed the current work budget. If a late
record is invalid, `insi run` publishes no lane file from that run.
The caller validates the complete lane file before copying bytes,
and the final link refuses to replace an existing JSON file.

An independent standard JSON parser checked both example bodies,
all 128 ASCII values in each tag position, and additional independent
signed readings and control characters. This verifies the local
response body, not web or production API readiness.
