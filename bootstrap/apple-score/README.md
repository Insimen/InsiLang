# Generate an Apple Silicon score object in InsiLang

[The generator](score.insi) produces a **376-byte macOS ARM64 Mach-O object** with the
C ABI function `int64_t insi_score_v0(int32_t input)` (`_insi_score_v0` in Mach-O). It
computes `(input × weight + bias) / 100` and truncates toward zero. Set signed
`weight` and `bias` between −4,096 and 4,096 at build time. The host supplies the
signed 32-bit input later. Its full range fits because the numerator magnitude never
exceeds `2^43 + 2^12`.

The linked function, not Swift or the build script, performs the
calculation. InsiLang encodes eight ARM64 instructions: extend the input,
load the signed weight, multiply, load the signed bias, add, load the
divisor, divide, and return. Only caller-saved `x0` and `x9` change.
There are no memory loads or stores, imports, relocations, syscalls,
or secondary entry points. The object is not executable on its own.

## Generate from source on Linux x86-64

Run from the repository root with Bash and GNU coreutils. The pinned
[binary-output bootstrap](../bytes/README.md) emits all object bytes.
[Layout source](layout.insi) computes offsets and packs fields from the
checked-in [header](header.txt), [table](tables.txt), and
[symbol](symbol.txt) records. The script only passes bounded invocations,
checks sizes and assembles their binary outputs. It does not calculate
the score or choose instructions.

```bash
(
    set -euo pipefail
    export LC_ALL=C
    umask 077
    test "$(uname -s)" = Linux
    test "$(uname -m)" = x86_64
    pkg="$PWD/bootstrap/apple-score"
    work=$(mktemp -d "$PWD/.insi-apple-score.XXXXXXXX")
    trap 'rm -rf -- "$work"' EXIT
    (cd "$pkg"; sha256sum --check --status source-sha256.txt)

    build_object() (
        seed=$1 source=$2 score=$3 weight=$4 bias=$5 destination=$6
        [[ "$weight" =~ ^-?(0|[1-9][0-9]{0,3})$ ]] || exit 2
        [[ "$bias" =~ ^-?(0|[1-9][0-9]{0,3})$ ]] || exit 2
        if [[ -e "$destination" || -L "$destination" ]]; then exit 2; fi
        stage=$(mktemp -d -- "$(dirname -- "$destination")/.insi-object.XXXXXXXX") || exit 2
        trap 'rm -rf -- "$stage"' EXIT

        { cat -- "$score" && printf '%s\n' '%%' "entry_word($weight)" \
            "affine_word($bias)" 'denominator_word(0)' 'exit_word(0)'; } |
            "$seed" > "$stage/text" || exit 2
        for part in header tables symbol; do
            { cat -- "$source/layout.insi" && printf '%s\n' '%%' &&
                cat -- "$source/$part.txt"; } | "$seed" > "$stage/$part" || exit 2
        done
        test "$(wc -c < "$stage/header")" -eq 184 || exit 2
        test "$(wc -c < "$stage/tables")" -eq 128 || exit 2
        test "$(wc -c < "$stage/text")" -eq 32 || exit 2
        test "$(wc -c < "$stage/symbol")" -eq 32 || exit 2
        cat -- "$stage/header" "$stage/tables" "$stage/text" "$stage/symbol" > "$stage/complete" || exit 2
        test "$(wc -c < "$stage/complete")" -eq 376 || exit 2
        ln -T -- "$stage/complete" "$destination"
    )

    for side in a b; do
        dir="$work/$side"
        mkdir -- "$dir"
        cp -- "$pkg"/{score.insi,layout.insi,header.txt,tables.txt,symbol.txt,cases.txt} "$dir/"
        tr a-f A-F < bootstrap/bytes/linux-x86_64.hex | basenc --base16 --decode > "$dir/seed"
        printf '%s  %s\n' \
            d2716b2e8394d7857a763152f4f8bf71a25f92595384bc5de8039f6291bcff8a "$dir/seed" |
            sha256sum --check --status
        chmod 700 "$dir/seed"
        sed 's/let divisor = 100/let divisor = 50/' "$dir/score.insi" > "$dir/divisor50.insi"

        while read -r name weight bias divisor extra; do
            [[ "$name" =~ ^[a-z0-9_]+$ && -z "$extra" ]]
            case "$divisor" in
                100) score="$dir/score.insi" ;;
                 50) score="$dir/divisor50.insi" ;;
                  *) exit 2 ;;
            esac
            build_object "$dir/seed" "$dir" "$score" "$weight" "$bias" "$dir/$name.o"
        done < "$dir/cases.txt"
        (cd -- "$dir"; sha256sum --check --status "$pkg/object-sha256.txt")
    done
    for object in "$work/a/"*.o; do
        cmp -- "$object" "$work/b/$(basename -- "$object")"
    done

    dir="$work/a"
    if build_object "$dir/seed" "$dir" "$dir/score.insi" 125 4097 "$dir/bad.o" \
        > "$dir/bad.stdout" 2> "$dir/bad.stderr"; then exit 2; fi
    test ! -s "$dir/bad.stdout" && test ! -e "$dir/bad.o"
    grep -Fxq 'Invocation record 2: Score weight and bias must be between -4096 and 4096.' "$dir/bad.stderr"
    if build_object "$dir/seed" "$dir" "$dir/score.insi" 125 -50 "$dir/baseline.o"; then exit 2; fi
    ln -s -- baseline.o "$dir/existing-link.o"
    if build_object "$dir/seed" "$dir" "$dir/score.insi" 125 -50 "$dir/existing-link.o"; then exit 2; fi
    test "$(readlink -- "$dir/existing-link.o")" = baseline.o
    ln -T -- "$dir/baseline.o" "$dir/existing-alias.o"
    if build_object "$dir/seed" "$dir" "$dir/score.insi" -50 100 "$dir/existing-alias.o"; then exit 2; fi
    cmp -- "$dir/baseline.o" "$dir/existing-alias.o"
    (cd -- "$dir"; sha256sum --check --status "$pkg/object-sha256.txt")

    if [[ -n "${INSI_APPLE_SCORE_OUT:-}" ]]; then
        ln -T -- "$dir/baseline.o" "$INSI_APPLE_SCORE_OUT"
    fi
    printf '%s\n' 'Ten ARM64 objects rebuilt twice with identical verified bytes.'
)
```

To keep the baseline object for the native check, set `INSI_APPLE_SCORE_OUT`
to a new file on this same filesystem before running the block. The
last link will not replace an existing file, symlink, or installed app.
No generated object is checked into the repository.

## Link one verified object on an authorized Apple Silicon Mac

Use an existing Xcode installation. If you transferred the generated
baseline object from Linux, set `INSI_APPLE_SCORE_OBJECT` to that local
file. A host links only one variant, since they define the same symbol.
The temporary C declaration below describes its typed link interface.
The optional Swift smoke test calls it; no scoring algorithm is in the host.

```sh
(
    set -eu
    umask 077
    test "$(uname -s)" = Darwin
    test "$(uname -m)" = arm64
    work=$(mktemp -d ./insi-apple-score-link.XXXXXXXX)
    trap 'rm -rf -- "$work"' 0
    cp -- "$INSI_APPLE_SCORE_OBJECT" "$work/score.o"
    printf '%s  %s\n' \
        c48d444976ead3b075165a039b2b0d277a83e55538fdea72fcbea299c34f2404 "$work/score.o" |
        shasum -a 256 -c
    cat > "$work/InsiNativeScore.h" <<'HEADER'
#include <stdint.h>
int64_t insi_score_v0(int32_t input);
HEADER
    cat > "$work/module.modulemap" <<'MODULE'
module InsiNativeScore {
  header "InsiNativeScore.h"
  export *
}
MODULE
    cat > "$work/Smoke.swift" <<'SWIFT'
import InsiNativeScore
precondition(insi_score_v0(160) == 199)
precondition(insi_score_v0(-160) == -200)
precondition(insi_score_v0(0) == 0)
print("Three native InsiLang score checks passed.")
SWIFT
    xcrun --sdk macosx swiftc -target arm64-apple-macos13.0 -O \
        -I "$work" "$work/Smoke.swift" "$work/score.o" -o "$work/smoke"
    "$work/smoke"
)
```

## Object layout and verified scope

| File bytes | Content |
| --- | --- |
| 0–31 | ARM64 `mach_header_64`, type `MH_OBJECT`, four load commands. |
| 32–183 | Segment command and one four-byte-aligned `__TEXT,__text` section. |
| 184–207 | macOS minimum version 13.0; no SDK version or build tool asserted. |
| 208–311 | One external section symbol and no undefined symbols. |
| 312–343 | Eight ARM64 instructions generated by `score.insi`. |
| 344–375 | Symbol entry and `_insi_score_v0` string. |

Two clean Linux x86-64 roots built all ten objects byte for byte. LLVM
inspection found only the expected section, symbol and instructions.
Cloud comparisons checked 2,850 inputs against
[the matching Wasm scorer](../bytes/wasm.md) and independent arithmetic.
Cloud inspection did not execute ARM64 machine instructions.

On an Apple Silicon Mac, Xcode **27.3 (27C47)** with **Swift 6.4.4**
and **macOS SDK 27.3** linked and executed the baseline, changed-weight
and source-edited divisor-50 objects. All **855 native calls** matched
the independent expected results, including signed 32-bit endpoints.
Targeting `arm64-apple-macos13.0` does not mean the test was run on
macOS 13 itself.

This is a linkable native numerical checkpoint, not a general InsiLang
compiler, runtime, native UI or deployable app. An iOS, simulator,
Windows, Linux ARM64, or Intel macOS object would be a separate target
and is not supplied. SwiftUI linkage and device tests are separate.
