# Sample the native Linux monotonic clock

The optional [Linux x86-64 adapter](linux-x86_64.hex) uses
`clock_gettime(CLOCK_MONOTONIC)`. Only after matching the
[v0 request](README.md#monotonic-milliseconds-v0) through EOF does it
read the clock. It checks nonnegative seconds and `0 <= nanoseconds
< 1,000,000,000`, then returns checked `seconds * 1000 + nanoseconds /
1000000`, truncating the fractional millisecond. Invalid input, a kernel
error or numeric overflow returns status 2 with no stdout or stderr.

The executable reads at most nine input bytes; a ninth byte is an
error. It writes a single result of at most 20 bytes. Completion can
block on a host input that never reaches EOF or a blocking output
transport. There is no internal wall-clock deadline; a host
should enforce one when needed. A final I/O error or short write is
not success, and the caller must discard output on nonzero status.

## Pass two explicit readings to InsiLang

First unpack the verified stock `./insi` from the
[Linux x86-64 launcher guide](../launcher/README.md#unpack-and-try-it).
From the repository root with GNU coreutils, the following uses the
optional adapter twice and passes the two validated values to the
[Insi elapsed-time function](elapsed.insi). The sleep only separates
the two local observations; the host does not compute the difference.
Everything created by this example is temporary.

```sh
(
    set -eu
    export LC_ALL=C
    umask 077
    test "$(uname -s)" = Linux
    test "$(uname -m)" = x86_64
    test -x ./insi
    work=$(mktemp -d ./.insi-host-clock.XXXXXXXX)
    trap 'rm -rf -- "$work"' 0
    tr 'a-f' 'A-F' < bootstrap/host/linux-x86_64.hex |
        basenc --base16 --decode > "$work/mono-ms"
    if ! printf '%s  %s\n' 'ac5ff21a6c7ae45e446181a1da63b12e227cf72f6f916b401b9f0c08fb458c22' \
        "$work/mono-ms" | sha256sum --check --status; then
        printf '%s\n' 'InsiLang Linux clock adapter checksum failed.' >&2
        exit 2
    fi
    chmod 700 "$work/mono-ms"
    cp -- bootstrap/host/elapsed.insi "$work/model.insi"
    cd "$work"

    reading() {
        value=$(cat -- "$1") || return 2
        case $value in ''|*[!0-9]*|0[0-9]*) return 2 ;; esac
        test "$(printf '%s' "$value" | wc -c)" -le 19 || return 2
        printf '%s\n' "$value" | cmp - "$1" || return 2
        if test "$(printf '%s' "$value" | wc -c)" -eq 19; then
            printf '%s\n' "$value" 9223372036854775807 | sort --check=quiet || return 2
        fi
        printf '%s' "$value"
    }

    printf 'mono-ms\n' | timeout 2s ./mono-ms > before
    sleep 0.02
    printf 'mono-ms\n' | timeout 2s ./mono-ms > after
    start=$(reading before)
    finish=$(reading after)
    printf 'elapsed_ms(%s, %s)\n' "$start" "$finish" > elapsed.records
    ../insi run model.insi elapsed.records actual.txt
    cat actual.txt

    printf '%s\n' 'elapsed_ms(10, 42)' 'elapsed_ms(100, 100)' > checks.records
    ../insi run model.insi checks.records checks.txt
    printf '%s\n' 32 0 | cmp - checks.txt

    printf '%s\n' 'elapsed_ms(10, 42)' 'elapsed_ms(42, 10)' > bad.records
    if ../insi run model.insi bad.records bad.txt 2> bad.err; then exit 2; fi
    test ! -e bad.txt
    grep -Fxq 'Invocation record 2: The later monotonic reading is smaller than the earlier one.' bad.err

    if printf 'mono-ms\n\n' | timeout 2s ./mono-ms > bad-wire 2> bad-wire.err; then exit 2; fi
    test ! -s bad-wire && test ! -s bad-wire.err
)
```

The first value is the actual nonnegative elapsed milliseconds computed
by InsiLang. It varies with scheduling; it is not a benchmarking claim.
Neither the native adapter nor the guest opens files; the example host
and stock launcher manage the explicit files in this temporary directory.

## Review and verification

The decoded adapter is a **427-byte ELF**. A single `PT_LOAD` is
read/execute; `GNU_STACK` is read/write and nonexecutable. The entry is
`0x4000b0`. No dynamic linker, file opens, network syscalls, elevated
privileges, or stock launcher changes are needed.

| File offset | Code |
| --- | --- |
| `0xb0–0xe2` | Reserve 64 bytes on the stack and read bounded fragments. |
| `0xe3–0x100` | Check length and exact command after EOF. |
| `0x101–0x11a` | Make Linux `clock_gettime` call and validate kernel success. |
| `0x11b–0x15c` | Check timespec bounds and signed multiply/add. |
| `0x15d–0x17c` | Format decimal backward into the bounded stack. |
| `0x17d–0x1aa` | One exact write, then exit; failure has no error text. |

On native Linux x86-64, two clean decodes were byte-identical. Tests
checked 129 successful calls against the host monotonic clock, including a
fragmented request with no early output, and rejected 2,309 malformed
frames with empty stdout and stderr. Separate scratch-only copies
injected 19 synthetic timespec or kernel-return cases into the same
conversion and output code, including the exact signed-64-bit limit
and the next millisecond. Two ordinary descriptor-failure tests
also passed. The stock Insi example consumed 48 actual pairs of
adapter readings, matched independently calculated elapsed values,
accepted both signed-64-bit endpoint cases, and discarded four batches
with a bad later record. These are component tests, not OS portability,
hardening or process-memory measurements.

The adapter's bytes are pinned, not rebuilt from reviewable native
source by this procedure. The InsiLang elapsed-time function is compiled
by the unchanged stock launcher. This feature does not implement a host
GUI, grant the guest clock access or verify a non-Linux platform.
