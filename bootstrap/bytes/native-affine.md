# Compile a native affine expression

The [InsiLang compiler slice](native-affine-text.insi) reads a small
expression such as `x*2+3` and builds a Linux x86-64 command. The command
reads exactly one **signed little-endian i32** from stdin and writes
one **signed little-endian i64** to stdout. A missing or extra input byte
is an error. The same executable returns `11` for `4` and `-5` for `-4`.

The compiler accepts `x*`, an optional minus sign and one to three
digits for the multiplier, then `+` or `-` and one to three digits for
the bias. There are no spaces, nested expressions or other operators.
The [example expression](native-affine-model.txt) is compiled as source,
not used as the native program's input. Changing it changes the
executable. The two coefficients remain in −999 to 999, so all
signed i32 inputs have a representable i64 result.

## Build and check in two independent directories

Run in a checkout on Linux x86-64 with GNU coreutils and `readelf`.
Only execute the two exact known examples after the digest checks
below. Nothing is installed and generated executables are not tracked.

```sh
(
    set -eu
    umask 077
    test "$(uname -s)" = Linux
    test "$(uname -m)" = x86_64
    pkg="$PWD/bootstrap/bytes"
    first=$(mktemp -d ./.insi-native-a.XXXXXXXX)
    second=$(mktemp -d ./.insi-native-b.XXXXXXXX)
    trap 'rm -rf -- "$first" "$second"' 0
    seed_hash=d2716b2e8394d7857a763152f4f8bf71a25f92595384bc5de8039f6291bcff8a
    score_hash=c71c1dda78405559f5267fc837525993b488464424a1b496dc3d9c360fcd2508
    edited_hash=995569c077a31feb5b4f8bded7578b04862c1cf56d8c84a3fe9239b8762dc5bc

    check() {
        printf '%s  %s\n' "$1" "$2" | sha256sum --check --status
    }
    seed() {
        tr 'a-f' 'A-F' < "$pkg/linux-x86_64.hex" | basenc --base16 --decode > "$1/seed"
        check "$seed_hash" "$1/seed"
        chmod 700 "$1/seed"
    }
    build() (
        target=$1 model=$2
        hex=$(od -An -v -tx1 "$model" | tr -d '[:space:]') || exit 1
        hex=${hex%0a}
        {
            cat "$pkg/native-affine-text.insi" &&
                printf '%s\n' '%%' &&
                sed "s/INPUT/hex\"$hex\"/" "$pkg/native-affine-text.txt"
        } | "$target/seed" > "$target/text.bin" || exit 2
        bytes=$(wc -c < "$target/text.bin") || exit 1
        test "$bytes" -eq 128 || exit 1
        {
            cat "$pkg/native-affine-header.insi" &&
                printf '%s\n' '%%' &&
                sed "s/TEXT_WORDS/$((bytes / 8))/" "$pkg/native-affine-header.txt"
        } | "$target/seed" > "$target/header.bin" || exit 2
        test "$(wc -c < "$target/header.bin")" -eq 176 || exit 1
        cat "$target/header.bin" "$target/text.bin" > "$target/score"
    )

    seed "$first"
    seed "$second"
    build "$first" "$pkg/native-affine-model.txt"
    build "$second" "$pkg/native-affine-model.txt"
    cmp -- "$first/score" "$second/score"
    test "$(wc -c < "$first/score")" -eq 304
    check "$score_hash" "$first/score"
    check "$score_hash" "$second/score"
    readelf -hW -lW "$first/score"
    chmod 700 "$first/score"
    test "$(printf '\004\000\000\000' | "$first/score" | od -An -td8 | tr -d '[:space:]')" = 11
    test "$(printf '\374\377\377\377' | "$first/score" | od -An -td8 | tr -d '[:space:]')" = -5

    mkdir "$first/edited" "$second/bad"
    cp -- "$first/seed" "$first/edited/seed"
    cp -- "$second/seed" "$second/bad/seed"
    printf '%s\n' 'x*-3-7' > "$first/edited/model.txt"
    build "$first/edited" "$first/edited/model.txt"
    check "$edited_hash" "$first/edited/score"
    chmod 700 "$first/edited/score"
    test "$(printf '\004\000\000\000' | "$first/edited/score" | od -An -td8 | tr -d '[:space:]')" = -19

    printf '%s\n' 'x*2,3' > "$second/bad/model.txt"
    rc=0
    build "$second/bad" "$second/bad/model.txt" 2> "$second/bad/error" || rc=$?
    test "$rc" -eq 2
    test ! -s "$second/bad/text.bin" && test ! -e "$second/bad/score"
    grep -Fx 'Invocation record 8: Expected x*multiplier followed by + or - and a decimal bias.' "$second/bad/error"

    rc=0
    printf '\004\000\000\000\000' | "$first/score" > "$first/bad-result" || rc=$?
    test "$rc" -eq 2 && test ! -s "$first/bad-result"
)
```

The shell transports source bytes, counts text words for the header
and assembles two validated regions. It does not parse the expression,
choose machine instructions, or compute the score. The compile-time
parser and signed instruction immediate generation are in InsiLang.

## Layout and what remains

- Bytes 0–175: the [InsiLang header generator](native-affine-header.insi)
  lays out the ELF header, one read-execute load segment, and a
  non-executable stack declaration. No dynamic loader or named sections
  are needed.
- Bytes 176–303: the [text words](native-affine-text.txt) describe a
  new fixed stdin/stdout/exit scaffold. The compiler fills the signed
  multiplier at offsets 236–239 and bias at 244–247. The generated
  program reads to EOF with a five-byte sentinel, accumulates partial
  reads/writes and retries interruptions. An actual stdout failure
  can still interrupt writing the result.
- The header and text occupy **176 and 128 bytes** respectively. Each
  uses the unchanged 256-byte raw-output budget independently. Joining
  them yields **304 bytes** without raising a runtime cap. Native text
  ends with four word-alignment bytes; the other bytes implement input,
  arithmetic, and output.

Tests exercised malformed source, native short or extra input,
fragmented pipe writes, signed i32 endpoints, two independent build
roots, changed expression text and a changed compiler source. This
is reproducible generation of the checked example artifact, not
a rebuild of the evaluator or a general compiler. A next step is to
generate label offsets and branch encodings symbolically in InsiLang,
then compile reviewed lexer and evaluator sources and compare two
clean builds for byte equality and behavioral parity.
