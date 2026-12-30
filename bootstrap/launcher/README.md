# Run InsiLang from local files

Use `insi` offline on Linux x86-64. Give it a source file and a separate data file; it
creates a new result file. The launcher handles integers, text, bounded vectors, and
the reusable integer view shown in the cached two-layer example:

```sh
insi run model.insi input.txt output.txt
```

For a larger file of integer-vector results, use the opt-in
[`insi stream` command](stream.md). Ordinary `run` and its limits
are unchanged. To check and join a local library with its application,
use [`insi compose`](compose.md). It produces source for a later `run`
and does not execute an application function while composing.

After unpacking, run `./insi --help` for command syntax and limits, or
`./insi --version` for the development identity. Each switch must be the
only argument. Neither opens input or output files or starts an evaluator.

The launcher never replaces an existing destination. If a later record
fails, no new file is published and an existing file is untouched.
Use three names in the current working directory. Names may contain
1–255 printable ASCII bytes. A slash is not allowed, and `.` and `..`
are not valid names. The two inputs must be regular files, not directories or symbolic
links. Keep both inputs saved and unchanged while a run is in progress.

## Unpack and try it

This is a development build from the repository, not a signed release or
an installer. From the repository root on Linux x86-64, GNU coreutils
can decode and verify the executable once:

```sh
(
    set -eu
    export LC_ALL=C
    umask 077
    test "$(uname -s)" = Linux
    test "$(uname -m)" = x86_64
    stage=$(mktemp -d ./.insi-unpack.XXXXXXXX)
    trap 'rm -f -- "$stage/insi"; rmdir -- "$stage"' 0
    tr 'a-f' 'A-F' < bootstrap/launcher/linux-x86_64.hex |
        basenc --base16 --decode > "$stage/insi"
    if ! printf '%s  %s\n' '866e489b3cc1a2267dac5221e3360e2e27f5be413e930d2a72fad99bf3c222a8' "$stage/insi" |
        sha256sum --check --status; then
        printf '%s\n' 'InsiLang launcher checksum failed. Use the launcher file from this same Git revision.' >&2
        exit 2
    fi
    chmod 700 "$stage/insi"
    ln -T -- "$stage/insi" ./insi
)
```

The unpack step refuses to overwrite `./insi`. If that file already
exists, use a fresh checkout to try this development build. A checksum
failure prints an error and stops before making the executable available.
The version is `insi 0.0.0-dev (Linux x86-64)`: a development label, not a
signed or tagged release. The SHA-256 identifies these exact bytes. There
is no shell helper or dependency needed **at run time**. With the unpacked command, try the
[source classifier](../evaluator/classify.insi) and
[synthetic data](../../examples/support_queue/invocations.txt) in a fresh
directory:

```sh
(
    set -eu
    demo=$(mktemp -d ./.insi-demo.XXXXXXXX)
    cp -- bootstrap/evaluator/classify.insi "$demo/model.insi"
    cp -- examples/support_queue/invocations.txt "$demo/input.txt"
    (cd "$demo" && ../insi run model.insi input.txt output.txt)
    printf 'Saved %s/output.txt\n' "$demo"
    cat -- "$demo/output.txt"
)
```

The file contains `prioritize`, `standard queue`, `standard queue`, then
`prioritize`, one decision per line. The data file does not need a
`%%` line: the launcher inserts the separator between source and data.
The full frame is limited to 4,096 bytes; the evaluator accepts 1–32
records sharing 8,192 work units.

## Run matrix and cached two-layer models

Use the same unpacked `insi` for both examples; no separate executable
needs to be loaded. The source and invocation data stay in separate files.

```sh
(
    set -eu
    demo=$(mktemp -d ./.insi-ai-demo.XXXXXXXX)
    cp -- bootstrap/vector/dense_vector.insi "$demo/matvec.insi"
    cp -- bootstrap/vector/vectors.txt "$demo/features.txt"
    cp -- bootstrap/vector-cache/two_layer.insi "$demo/two_layer.insi"
    cp -- examples/two_layer/invocations.txt "$demo/records.txt"
    (cd "$demo" && ../insi run matvec.insi features.txt matrix.txt)
    (cd "$demo" && ../insi run two_layer.insi records.txt scores.txt)
    cat -- "$demo/matrix.txt" "$demo/scores.txt"
)
```

The first file starts with `[185,-42,51]`; the second starts with
`[140,20]`. Each vector is a bracketed line of signed decimal integers.
A vector batch cannot contain scalar or text results. Each vector has
at most 32 lanes and the batch at most 64 lanes (1,408 result bytes).
The [cache example](../vector-cache/README.md) uses one immutable
intermediate view of at most 16 signed lanes. Shared fuel, input and
file limits still apply. If any record fails, the whole result is
withheld.

The [packed int16 model](../packed-model/README.md) and
[binary output emitter](../bytes/README.md) use separate experimental
frame formats. This file command does not accept either one.

## Boundary and platform

Only the launcher implements file handling. It opens each named input
for metadata without following the final name as
a link, confirms it is a regular file, then reads the same inode through
its own descriptor. In ordinary `run`, it accepts at most 4,096 bytes of combined input
and 3,104 result bytes, with a sentinel byte in each buffer to reject
an oversized stream. The user’s stdin is not read. The InsiLang
source runs in a separate process on the existing stdio-only evaluator.

Ordinary `run` embeds the exact already-verified evaluator. It seals a
Linux memory file containing those bytes, starts the child by descriptor
rather than by name, and gives it only stdin, stdout, stderr and an
empty environment. It sets `NoNewPrivs` before executing it.

## Evaluator limits

Each child has ceilings of **1 second of CPU time, 32 MiB of virtual
address space, and 4 KiB for individual written files**, with core dumps
disabled. They apply only to the evaluator and never raise stricter
inherited limits. The address-space ceiling is not a measurement of RAM.
The launcher separately checks the 3,104-byte result bound.

A **two-second monotonic deadline** starts before the evaluator child is
created. The launcher waits for the timer or its own child process
descriptor. On timeout it terminates only that child, then discards the
result and leaves the destination untouched. This also covers a stopped
child or a child stuck writing to a full error pipe. A timeout returns
status 2; the diagnostic is best effort if standard error is writable.
The child also requests termination if its launcher process disappears.
The deadline does **not** cover opening or reading the input files,
syncing the output file, or other host I/O in the launcher.

Results are staged in an unnamed file in the current working directory, synced,
and linked into place **only after success**. The final link refuses any
existing name, including a directory or a dangling link. Directory
crash durability is not promised.

Use a local writable Linux filesystem with `O_TMPFILE` and no-replace
hard links, ordinary `procfs`, and a kernel allowing executable sealed
memory files, `execveat`, `close_range`, checked process limits,
a timer descriptor, and a process descriptor that can signal its own
child. If any required operation is unavailable, the launcher fails
instead of falling back. Before it can start the child, the launcher
must be allowed to stage its evaluator: 10,179 bytes for ordinary
`run` and 10,305 bytes for `stream`. A lower inherited file-size limit
can stop setup without publishing output; the launcher does not raise
the limit. Verified on Linux 6.18.64
x86-64 in Cloud; macOS, Windows, other architectures, and
network filesystems are not verified. Both processes run as the same
user; this restricts the evaluator interface, not the operating-system
rights of arbitrary native code. The launcher is not a general sandbox
and does not promise a full-command wall-clock or host I/O deadline.

## Review and test

- Launcher ELF: **18,679 bytes**, SHA-256 above. The composition and help
  entry starts at `0x41e7`; other arguments retain the old metadata and
  run/stream dispatch. The previous code and data at `[0x100,0x41e7)` are
  unchanged. The [separate compose validator](compose.md) neither changes
  the ordinary evaluator nor runs an application record. The exact 10,179
  embedded evaluator bytes
  start at `0xe17` and have SHA-256
  `d2d4ba495bd1a0643750cd09a2e582a8f1cec1347d32e5e1f69037c8e2eb3bd5`.
- Entrypoints: `0x3a6` atomic publish, `0x597` input inode check,
  `0x6a7` bounded read, `0x7f5` prepare the deadline,
  `0x8a1` wait on descriptors, `0x93d` terminate/reap on timeout,
  and `0xa09` clamp the child's resource limits. The timeout signals
  via the child process descriptor, never a numeric PID fallback.
  The embedded pinned evaluator (historical revision 311ea40)
  is the exact tested cache-capable evaluator and uses only stdin,
  stdout, stderr, and exit.
- The preceding launcher revision passed **83 file checks** and **47 guard checks**
  on native Linux x86-64. Tests observed child limits, no inherited
  descriptors beyond 0–2, an empty environment, and `NoNewPrivs`.
  Stopped and blocked child tests verified no publication and no
  replacement; one also verified a stricter inherited address-space
  limit. A separate **492-case file suite** compared legacy paths and
  checked matrix, cache, and late-error behavior. The [validation recipes](validation.md) reproduce the artifact,
  ordinary file outcomes, child limits, a blocked-child timeout, and
  checked matrix, cached-model, and late vector-error cases.

The [isolated stream validation](stream.md) checks bounded multi-frame
behavior and describes exactly how the typed companion is sealed.

This verifies fixed machine bytes and observed behavior. A reviewable
source-to-binary rebuild, CI, signed packaging, and cross-platform
release remain separate work.
