# Write model decisions to a file

For a single executable command, use [the Linux launcher](../../bootstrap/launcher/README.md).
This page documents the separate shell-based fallback.

Run from the repository root on **Linux x86-64** with a POSIX shell and
GNU coreutils. The current [InsiLang classifier](../../bootstrap/evaluator/classify.insi)
reads synthetic [invocation records](invocations.txt) from a separate
file. It evaluates all records before the recipe creates
`queue-decisions.txt`.

Paste this block into your terminal:

```sh
(
    set -eu
    export LC_ALL=C
    umask 077
    test "$(uname -s)" = Linux
    test "$(uname -m)" = x86_64

    hex=bootstrap/evaluator/linux-x86_64.hex
    model=bootstrap/evaluator/classify.insi
    data=${INSI_QUEUE_DATA:-./examples/support_queue/invocations.txt}
    output=./queue-decisions.txt

    test -r "$hex" && test -f "$model" || {
        printf '%s\n' 'Run this from the InsiLang repository root.' >&2
        exit 1
    }
    test -f "$data" || { printf 'Not a regular data file: %s\n' "$data" >&2; exit 1; }

    work=$(mktemp -d ./.insilang-queue.XXXXXXXX)
    trap 'rm -f -- "$work/seed" "$work/frame" "$work/decisions"; rmdir -- "$work"' 0
    tr 'a-f' 'A-F' < "$hex" | basenc --base16 --decode > "$work/seed"
    printf '%s  %s\n' '62a4291ea7968ea28c39c035b0aa02d1a18127126abc132722eeb96257dcecb7' "$work/seed" |
        sha256sum --check --status
    chmod 700 "$work/seed"

    {
        head -c 4097 -- "$model" &&
        printf '\n%s\n' '%%' &&
        head -c 4097 -- "$data"
    } > "$work/frame" || exit 1
    "$work/seed" < "$work/frame" > "$work/decisions"
    ln -T -- "$work/decisions" "$output"
    printf 'Wrote %s\n' "$output"
)
```

The expected contents of `queue-decisions.txt` are:

```text
prioritize
standard queue
standard queue
prioritize
```

To try other inputs, change the `data` line or set `INSI_QUEUE_DATA` to
another local file. Put one `classify_text([weights],[features])` invocation
on each nonblank line. This is neither CSV nor a second InsiLang program.
Keep the source and entire framed input within 4,096 bytes; the evaluator
accepts 1–32 records sharing 8,192 work units. It checks array lengths,
integer bounds, and the model score before returning a label. See
[the evaluator limits](../../bootstrap/evaluator/README.md#bounds-and-validation).

To see the failure behavior, copy the input file, replace its last line
with `classify_text([1],[2,3])`, and rerun with the copy as `data`. The
model reports a length mismatch and the recipe does not publish output.
An existing `queue-decisions.txt` stays untouched. Even on success, the
final step refuses an existing destination rather than overwriting it.
For another successful run, choose a new `output` filename in the repository
directory. This workflow needs a writable filesystem that supports hard
links, as it publishes a complete file from the same directory.

This is a usable checkout-based recipe, not an installed command or
release. A standalone CLI still needs a packaged, versioned executable
and file arguments, with validation on each supported platform.
