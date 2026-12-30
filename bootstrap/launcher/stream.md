# Stream a bounded file of vector results

This Linux x86-64 development command reads invocation lines in small groups and creates one result file:

```sh
insi stream model.insi input.txt output.txt
```

Use the same [unpacked launcher](README.md#unpack-and-try-it) and three
filenames in the current directory. The inputs must be regular files;
the same no-overwrite rule as ordinary `run` applies. Every invocation must produce an integer
vector. Scalar integers and text are refused, including text that
looks like a vector. Different vector sizes are permitted within a
frame's result limit. Keep both input files unchanged while scoring.

## Try 256 sensor readings

From the repository root after unpacking the development launcher:

```sh
(
    set -eu
    work=$(mktemp -d ./.insi-device-stream.XXXXXXXX)
    cp -- examples/device_health/model.insi "$work/model.insi"
    i=0
    while [ "$i" -lt 128 ]; do
        printf '%s\n' 'score([20,16,84,24])' 'score([75,25,20,35])'
        i=$((i+1))
    done > "$work/input.txt"
    test "$(wc -c < "$work/input.txt")" -gt 4096
    (cd "$work" && ../insi stream model.insi input.txt scores.txt)
    test "$(wc -l < "$work/scores.txt")" -eq 256
    i=0
    while [ "$i" -lt 128 ]; do
        printf '%s\n' '[24,7188,7851]' '[6579,7,8024]'
        i=$((i+1))
    done | cmp - "$work/scores.txt"

    head -n 24 -- "$work/input.txt" > "$work/bad.txt"
    printf '%s\n' 'score([50,50,50,101])' >> "$work/bad.txt"
    if (cd "$work" && ../insi stream model.insi bad.txt withheld.txt) \
        > "$work/bad.stdout" 2> "$work/bad.stderr"; then
        exit 1
    else
        test "$?" -eq 2
    fi
    test ! -e "$work/withheld.txt" && test ! -s "$work/bad.stdout"
    grep -Fx 'Invocation record 25: Each sensor reading must be between 0 and 100.' "$work/bad.stderr"
    printf 'Saved %s/scores.txt; the failed batch wrote nothing.\n' "$work"
)
```

The last test rejects the 25th reading, after three earlier groups of
eight passed. The result file is not published. Invocation diagnostics
number nonblank records from the start of the original input file.
Source errors still report source lines. Whole-stream errors and
deadlines do not invent a row number.

## Bounds and atomic publication

| Resource | Limit |
| --- | ---: |
| Model source | 2,044 bytes |
| Data file | 65,536 bytes, 1–256 nonblank LF-terminated records |
| Per record | 256 bytes, including the final LF (CRLF can be used) |
| Per group | Up to 8 records, 4,096 combined frame bytes, 8,192 work units, 64 vector lanes |
| All results | 32,768 bytes, staged in one unnamed file |
| Evaluator time | At most 2 seconds per child and a 5-second cumulative evaluation window |

Only one evaluator runs at a time. It reloads and checks the same
bounded model for each group. Each group has a fixed 2 KiB input
window; the parent uses the existing fixed writable mapping. This
does not load the whole dataset or accumulate all scores in memory,
but it does not measure peak process RAM. Up to 32 children may be
created sequentially. If a group exceeds its evaluator limits it
fails; there is no automatic subdivision or retry.

The child keeps the existing CPU, address-space, file-size and core
ceilings, and never raises stricter inherited limits. The launcher's
timer is clamped to the shorter of two seconds and the remaining
five-second window for each child. The window does not interrupt
host file reads, sync, or other filesystem calls. The launcher checks
the clock again before final publication. It syncs and links the
result only after all groups and EOF checks succeed. An existing
destination is always preserved, even if another process creates it
while scoring. This is not a general host sandbox or a platform release.

## Byte-level review

Verify the launcher SHA-256 in [the unpack guide](README.md#unpack-and-try-it).
The 18,679-byte executable keeps the original ordinary and stream code,
and both evaluator payloads, unchanged. The stream path still dispatches
at file offset `0x35da` after the composition and help/version checks.

For `stream` only, the launcher creates a fresh 10,305-byte memory
file from the pinned evaluator. Its additional read-execute code
begins at offset `0x27c3`; the original writable arena is not resized.
The launcher seals this companion before execution. SHA-256:
`91170ce50ce8ab0a13cd09db1a5360e7c773549733eba0bca2cef1903cc56cf2`.

The companion validates vector results at the native result-type
dispatch, before a nonvector can run. The final group type check
remains a fallback and does not attach a row to a whole-group error.
To locate a record, the launcher gives its own sealed child one
bounded private argument containing the count of records in earlier
accepted groups. Every accepted group has one vector per nonblank
record. The evaluator validates that argument and adds the count
only inside its invocation prefix routine, immediately before
formatting the row number. No stderr scanning or replacement is
used. Source diagnostics, user-authored failure text, the old `run`
protocol and whole-file errors are not reinterpreted.

Native Linux x86-64 checks exercised 256 independent rows, exact
input and output size boundaries, late errors, refusal of preexisting
names, and stricter inherited limits. The stock child timeout and a
test-only shorter global window both withheld results with a blocked
error sink. These checks verify the exact bytes used here, not a
source-to-binary rebuild or portable runtime.
