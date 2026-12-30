# Decode a JSON request and return a JSON response

Pass one compact JSON object to the [request
decoder](../../stdlib/json_request_ascii.insi). Feed its two typed fields to the
[calibration response writer](../calibrated_json/README.md). For example:

```json
{"t":"A1","r":25}
```

The result is `{"t":"A1","v":44}` when parsed as JSON.
The fixed 32-byte response uses `\u00hh` escapes and spaces before its
integer. The calibration function computes `2 * r - 6` in InsiLang.

## Exact request schema

- The keys are exactly `t`, then `r`, with no spaces outside the tag,
  no duplicate or unknown fields, no trailing bytes, and no final newline.
- `t` decodes to exactly two printable ASCII characters (`0x20`–`0x7e`).
  Use `\"` for quote and `\\` for backslash. A slash is written directly.
  Other valid JSON escapes, Unicode, raw control characters and UTF-8 tags
  are outside this subset and rejected rather than interpreted.
- `r` is a JSON decimal integer from −10,000 through 10,000. There are
  no leading zeroes, plus signs, decimals, exponents or quoted numbers.
  The JSON spelling `-0` is accepted as zero.
- A request occupies 16–23 raw bytes. The lower bound follows from the
  required fields; the upper bound is enforced as well as field checks.

The two checked-in fixture files deliberately have no trailing newline.
Many applications generate otherwise valid JSON with a different order
or whitespace. This example does not accept those serializations and
is not a general-purpose JSON parser or a web server.

## Run both stages from local files

First unpack the verified stock `./insi` from the
[Linux x86-64 launcher guide](../../bootstrap/launcher/README.md#unpack-and-try-it).
From the repository root, this block uses GNU coreutils, `od` and `awk`.
It works in its own temporary directory and opens no socket.

```sh
(
    set -eu
    export LC_ALL=C
    umask 077
    test -x ./insi
    work=$(mktemp -d ./.insi-json-exchange.XXXXXXXX)
    trap 'rm -rf -- "$work"' 0
    cp -- stdlib/json_request_ascii.insi stdlib/json_ascii.insi \
        examples/calibrated_json/reading.insi examples/json_exchange/request_*.json "$work/"
    cd "$work"
    ../insi compose json_ascii.insi reading.insi response.insi

    frame_request() {
        request=$1
        width=$(wc -c < "$request") || return 2
        if test "$width" -lt 16 || test "$width" -gt 23; then
            printf '%s\n' 'Expected 16 to 23 raw request bytes.' >&2
            return 2
        fi
        od -An -v -tx1 -- "$request" > request.octets || return 2
        tr -d ' \n' < request.octets > request.hex || return 2
        test "$(wc -c < request.hex)" -eq "$((2 * width))" || return 2
        printf '%s' 'decode_calibration_request(hex"'
        cat request.hex && printf '%s\n' '")'
    }

    response_record() {
        awk '
            NR != 1 || $0 !~ /^[0-9]+$/ || length($0) > 10 { bad = 1; next }
            {
                word = $0 + 0
                hi = int(word / 65536)
                tag = word - 65536 * hi
                second = int(tag / 256)
                first = tag - 256 * second
                if (hi > 20000 || first < 32 || first > 126 ||
                    second < 32 || second > 126) bad = 1
            }
            END {
                if (NR != 1 || bad) exit 2
                printf "calibrated_json(hex\"%02x%02x\", %d)\n", first, second, hi - 10000
            }
        ' "$1"
    }

    response_bytes() {
        awk '
            NR != 1 { bad = 1; next }
            /^\[[0-9,]+\]$/ {
                count = split(substr($0, 2, length($0) - 2), bytes, ",")
                if (count != 32) bad = 1
                for (i = 1; i <= count; i++)
                    if (bytes[i] !~ /^[0-9]+$/ || length(bytes[i]) > 3 || bytes[i] + 0 > 127) bad = 1
                next
            }
            { bad = 1 }
            END {
                if (bad || NR != 1 || count != 32) exit 2
                for (i = 1; i <= count; i++) printf "%c", bytes[i]
            }
        ' "$1"
    }

    respond() {
        label=$2
        destination=$3
        frame_request "$1" > "$label.request" || return 2
        ../insi run json_request_ascii.insi "$label.request" "$label.decoded" || return 2
        response_record "$label.decoded" > "$label.query" || return 2
        ../insi run response.insi "$label.query" "$label.lanes" || return 2
        response_bytes "$label.lanes" > "$label.staged" || return 2
        test "$(wc -c < "$label.staged")" -eq 32 || return 2
        ln -T -- "$label.staged" "$destination"
    }

    respond request_normal.json normal normal.json
    respond request_escaped.json escaped escaped.json
    printf '%s\n' '{"t":"\u0041\u0031","v":    44}' | cmp - normal.json
    printf '%s\n' '{"t":"\u0022\u005c","v":   -14}' | cmp - escaped.json
    cat normal.json escaped.json

    if respond request_escaped.json repeat normal.json 2> no-clobber.err; then exit 2; fi
    printf '%s\n' '{"t":"\u0041\u0031","v":    44}' | cmp - normal.json

    printf '%s' '{"t":"A1","r":1,"r":2}' > invalid.json
    if respond invalid.json invalid invalid-response.json 2> invalid.err; then exit 2; fi
    test ! -e invalid.decoded && test ! -e invalid-response.json
    grep -q '^Invocation record 1:' invalid.err

    cat normal.request invalid.request > late.request
    if ../insi run json_request_ascii.insi late.request late.decoded 2> late.err; then exit 2; fi
    test ! -e late.decoded
    grep -q '^Invocation record 2:' late.err
)
```

## Reuse the decoder

`decode_calibration_request(source: [byte])` returns the scalar integer
`65536 * (reading + 10000) + second_ascii * 256 + first_ascii`.
This is only a lossless transport for the two supported fields. The
recipe converts the file into a byte-view record, converts the one
validated integer into the encoder's arguments, and copies its result
lanes. It does not recognize JSON syntax or compute the calibration.

The decoder checks the complete byte shape; no field is exposed on a
failed frame. The launcher only publishes a stage's result after all
its records succeed, and the final link refuses overwrite. This guide
supports **one request per response** and does not install a command,
stream requests, open a listener, or add a host capability to InsiLang.
The same 4,096-byte frame, evaluator budget and launcher limits apply.

## Review the bounded checks

`request_word` packs fixed ASCII delimiters in big-endian order.
`request_unit` reads one printable tag character or a validated
two-byte escape and returns its byte plus the consumed width.
`request_tag` validates the opening literal and tracks the exact
offset where the following `","r":` must begin. `request_digit`
enforces decimal digits, forbidding an initial zero on a multi-digit
reading. `request_reading` validates the key separator, final closing
brace, presence of at least one digit and the calibration range before
returning the signed value. The length guard and digit checks keep the
decimal accumulation bounded before the result is exposed.

On the unchanged Linux x86-64 launcher, independent checks compared
29,103 accepted requests to a standard JSON parser, including every
allowed integer reading and every pair of printable ASCII tag characters.
They also rejected 1,832 distinct malformed requests and compared 172
serialized responses to independent exact bytes and parsed values.
