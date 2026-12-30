# Scalar bytecode v0 compatibility gate

The optional **four-operation scalar VM v0** packet labels stored instructions without
changing their bytes. It does not version InsiLang, the launcher, the native binary
frame, or the separate [clock capability](../../host/README.md). Raw consumers do not
detect this packet automatically.

| Offset | Field |
| --- | --- |
| 0–3 | ASCII `ISVM` (`49 53 56 4d`). |
| 4 | Version byte `00`. All other versions are rejected. |
| 5 | Payload byte count: even, 2–64. |
| 6 to EOF | Exactly that many original raw VM bytes, with no trailer. |

For example, `4953564d00060205011e0000` wraps the existing program
`0205011e0000`, which multiplies by 5 and adds 30. The integer argument
is separate from the packet. With input `400` the result is `2030`.
The pack does not certify provenance or authenticity. It identifies
one encoding and provides exact length validation.

## Two distinct checks

1. Capture at most 71 bytes of a stable local regular file. A capture
   longer than 70 bytes is invalid. Split the captured file into the
   first six bytes and **all** remaining bytes through EOF. Never use
   the declared count to truncate input. [The Insi packet reader](packet.insi)
   requires exactly six header bytes, v0 magic/version, an even 2–64-byte
   payload, and equality between its true size and the declared count.
   The two views are separate because a single stock byte view accepts
   at most 64 bytes. An unknown or incomplete packet is not sent to the
   raw VM. The checked payload is the same private snapshot used below.
2. Run the checked [scalar VM](../README.md) on the checked payload.
   The VM validates every instruction, including unreachable instructions,
   and enforces operands, signed-i32 arithmetic and 48 non-return steps.
   An acceptable envelope is **not** evidence of a valid program.

The archived source VM takes a decimal i32 argument and a raw byte view.
The generated native component takes the independent little-endian i32
followed by the same raw bytecode through EOF, and returns a little-endian
i64. It does not read the envelope directly. The stock evaluator still
enforces its own independent frame/resource limits.

## Reproduce the frozen behavior

Run from the repository root on Linux x86-64 with GNU coreutils.
To get the exact native component, run the
[native VM build recipe](../../native-vm/README.md#build-and-test-on-linux-x86-64)
with `INSI_NATIVE_VM_OUT` exported to a new file in your scratch space
on the same filesystem. Leave that variable pointing to the built
artifact for this check. Neither recipe replaces an existing target.

The [source digest manifest](source-sha256.txt) pins the reviewed reference
files, packet reader and golden data. A digest verifies expected content,
not the origin of a checkout. The checkpoint uses an archived raw runner and
the existing file launcher as independent launch paths for the Insi
source interpreter, and the separately generated native VM for
execution parity. A later implementation can run the same immutable
goldens without changing what v0 packet or raw bytecode means.

```sh
(
    set -eu
    export LC_ALL=C
    umask 077
    test "$(uname -s)" = Linux
    test "$(uname -m)" = x86_64
    native_source=$INSI_NATIVE_VM_OUT
    test -f "$native_source" && test ! -L "$native_source"
    sha256sum --check --status bootstrap/bytecode/v0/source-sha256.txt
    pkg="$PWD/bootstrap/bytecode/v0"
    work=$(mktemp -d "$PWD/.insi-scalar-abi.XXXXXXXX")
    trap 'rm -rf -- "$work"' 0

    decode() { tr a-f A-F | basenc --base16 --decode; }
    check() { printf '%s  %s\n' "$1" "$2" | sha256sum --check --status; }
    octets() { od -An -v -tx1 | tr -d '[:space:]'; }
    decode < bootstrap/launcher/linux-x86_64.hex > "$work/insi"
    decode < bootstrap/vector-cache/linux-x86_64.hex > "$work/archived"
    dd if="$native_source" of="$work/native" bs=1 count=577 status=none
    test "$(wc -c < "$work/native")" -eq 576
    check 866e489b3cc1a2267dac5221e3360e2e27f5be413e930d2a72fad99bf3c222a8 "$work/insi"
    check d2d4ba495bd1a0643750cd09a2e582a8f1cec1347d32e5e1f69037c8e2eb3bd5 "$work/archived"
    check c4f10a13ce52f32742e694bef0a908ccb5b9619834064fdb411985803e72d537 "$work/native"
    chmod 700 "$work/insi" "$work/archived" "$work/native"
    cp -- bootstrap/bytecode/scalar.insi "$work/scalar.insi"
    cp -- "$pkg/packet.insi" "$work/packet.insi"

    payload_hex() (
        incoming=$1
        test -f "$incoming" && test ! -L "$incoming" || exit 2
        dd if="$incoming" of="$work/capture" bs=1 count=71 status=none || exit 2
        length=$(wc -c < "$work/capture")
        test "$length" -ge 8 && test "$length" -le 70 || exit 2
        head_word=$(head -c 6 "$work/capture" | octets)
        program=$(tail -c +7 "$work/capture" | octets)
        cd "$work"
        printf 'scalar_v0_payload_bytes(hex"%s", hex"%s")\n' "$head_word" "$program" > packet.records
        rm -f -- verified
        ./insi run packet.insi packet.records verified || exit 2
        printf '%s\n' "$((length - 6))" | cmp - verified || exit 2
        printf '%s' "$program"
    )

    cd "$work"
    checked=0
    while read -r label wire i32le expected extra; do
        case "$label" in ''|*[!a-z0-9_]*) exit 2 ;; esac
        test -z "$extra"
        printf '%s' "$wire" | decode > packet.bin
        program=$(payload_hex "$work/packet.bin")
        printf '%s' "$i32le" | decode > input.bin
        test "$(wc -c < input.bin)" -eq 4
        number=$(od -An -td4 input.bin | tr -d '[:space:]')
        printf 'run_vm(hex"%s", %s)\n' "$program" "$number" > vm.records
        printf '%s' "$program" | decode > payload.bin
        cat input.bin payload.bin > vm.bin
        { cat scalar.insi; printf '\n%s\n' '%%'; cat vm.records; } > archived.frame

        prev=0 live=0 native=0
        ./archived < archived.frame > archived.out 2> archived.err || prev=$?
        rm -f -- stock.out
        ./insi run scalar.insi vm.records stock.out 2> stock.err || live=$?
        ./native < vm.bin > native.out || native=$?
        if test "$expected" = reject; then
            test "$prev" -eq 2 && test "$live" -eq 2 && test "$native" -eq 2
            test ! -s archived.out && test ! -e stock.out && test ! -s native.out
        else
            test "$prev" -eq 0 && test "$live" -eq 0 && test "$native" -eq 0
            printf '%s\n' "$expected" | cmp - archived.out
            cmp archived.out stock.out
            test "$(wc -c < native.out)" -eq 8
            test "$(od -An -td8 native.out | tr -d '[:space:]')" = "$expected"
        fi
        checked=$((checked + 1))
    done < "$pkg/golden.txt"
    test "$checked" -eq 20

    for bad in 4953564d01020000 4953564d00040000 4953564d0002000000 4953564d00; do
        printf '%s' "$bad" | decode > packet.bin
        if payload_hex "$work/packet.bin" > rejected 2> packet.err; then exit 2; fi
        test ! -s rejected
    done
    printf '%s\n' '20 scalar VM v0 golden cases passed on all three paths.'
)
```

The corpus includes original affine and edited conditional bytes, both
branch outcomes, signed operands, i32 endpoints, arithmetic overflow,
the 48-step limit, invalid unreachable code and a full 64-byte program.
The check reproduces the archived golden outcomes; it is not a proof
about every future implementation. A new incompatible format needs a
distinct version and a deliberate migration. Do not silently reinterpret
a v0 byte or fall back from an unknown packet version to raw execution.

Independent local verification checked every version byte, 1,020 magic
mutations, every declared count byte, all actual payload widths from 2 to
64, truncation/trailing data including 70 vs 71 bytes, and late rejects.
All 20 goldens agreed across the archived raw runner, current stock file
launcher and generated native component. This is a tested experimental
compatibility boundary for four operations, not release stability or a
promise of compatibility for all InsiLang features over time.
