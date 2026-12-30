# Review the frozen Linux evaluator

This map describes the exact `linux-x86_64.hex` artifact reviewed at
commit e35f5a2 (historical revision e35f5a2).
It does not describe the separate [original starter](../README.md).
The evaluator is a hand-encoded, checked-in machine-code listing, not
an executable rebuilt by the InsiLang examples.

- Hex listing at the frozen commit (historical revision e35f5a2),
  Git blob `1cb58cc15c9d06055f21f6efddbe1da8695b2819`.
- Decoded ELF: 7,527 bytes, SHA-256
  `022888ffdaf33b72b89c5a3c9e70cae03c2d31a106515b26e08a81440ba3c6be`.
- ELF64 little-endian x86-64 `ET_EXEC`, entry `0x400100`, zero sections.
  The loader uses three program headers. There is no interpreter or
  dynamic section for a linked runtime.

## File and memory map

The read/execute segment maps file offset `0` through `0x1d66` at
`0x400000`. The headers and padding occupy offsets before `0x100`.
Machine instructions are in `[0x100, 0x18f6)`; English diagnostics and
other constant bytes are in `[0x18f6, 0x1d67)`.

| File offsets | Where to look |
| --- | --- |
| `0x100` to `0x368` | Entry, bounded read, formatting, write, exit |
| `0x49e`, `0x96c`, `0x9a6`, `0xaf5` | Source parser, source/data divider, record loop, final output |
| `0xc0b`, `0xc8c`, `0xd7f`, `0xde7`, `0x1194` | Type parser, byte decoder, integer-array reader, expression compiler, instruction emitter |
| `0x11ad`, `0x1240`, `0x136b`, `0x13fc`, `0x1412` | Call frame, guard, fold, work meter, instruction dispatch |
| `0x155a`, `0x15ea`, `0x18e7` | Checked division, checked view, error output |

The separate zero-backed read/write segment is
`[0x410000, 0x413000)`, exactly 12 KiB. It is not executable. Ranges
below are half-open virtual addresses; gaps are reserved.

| Range | Use |
| --- | --- |
| `0x410000–0x411001` | Input and one extra byte for rejecting oversize input |
| `0x411100–0x411148` | Counts, parse and call depth, fuel, view tags, and source end |
| `0x411200–0x411600` | Eight 128-byte function descriptors |
| `0x411600–0x411810` | Two read-only argument slots, 264 bytes each |
| `0x411810–0x411890` | Third-scalar argument names, 16 bytes per function |
| `0x411900–0x411a00` | Local, comparison and return metadata, 32 bytes per function |
| `0x411a00–0x411c00` | 32 staged results, 16 bytes each |
| `0x411cec–0x411d01` | Decimal output buffer, including its newline |
| `0x412000–0x413000` | 256 compiled instructions, 16 bytes each; interpreted, not executed as machine code |

The third header is `GNU_STACK` with read/write and no execute flag.
The process also uses the native stack. Parse nesting (32), function
call depth (8) and live operands (96 across calls) are checked counts,
not a measurement of stack pages or resident memory.

## Boundaries worth rechecking

- All source and data together are limited to 4,096 bytes. The `%%`
  boundary separates source from 1–32 invocation records. Record data
  selects declared functions and supplies arguments; it cannot provide
  the evaluator's internal instruction stream.
- Expression calls resolve only earlier numeric functions. One or two
  arguments can be read-only views: 1–32 checked integer lanes or 0–64 decoded bytes.
  A third argument is scalar. View kinds and bounds are checked before a
  lane or byte is read. Arithmetic is checked; division rejects zero
  and signed minimum divided by −1 before using the hardware instruction.
- One batch shares 8,192 work units across executed instructions, loop
  entries, guard comparisons and chosen text returns. A loop is limited
  to 256 iterations. The input and parse limits, not the work meter,
  bound reading and parsing. Host I/O can still block.
- Numeric and static text results are staged until every record succeeds.
  Static text refers to a validated slice of source, not mutable input
  views. A validation or evaluation failure gives stderr and no numeric
  or text results on stdout. A host write failure during the final flush
  can still leave incomplete output; this is not an OS transaction.
- The three decoded Linux `syscall` instructions are at file offsets
  `0x117` (`read`, number 0), `0x33d` (`write`, number 1), and `0x367`
  (`exit`, number 60). The read path uses fd 0, and write callers use fd
  1 or 2. These are ordinary inherited streams, with no source-visible
  file, network, subprocess, or dynamic loading API.

## Verify these exact bytes

Run from the repository root of a **separate checkout of the pinned
commit e35f5a2b942706db6bdb1fb855d3c9a7f3eb247d** on Linux x86-64
with GNU coreutils and binutils. Do not run this block against a later
seed: the exact-size and digest checks are expected to reject it.
This checks the pinned digest **before** making a temporary copy
executable, checks its headers and decoded syscall sites, then runs
benign source examples. The digest checks integrity only if you trust this
reviewed digest or commit; it is not a publisher signature.

```sh
(
    set -eu
    export LC_ALL=C
    test "$(uname -s)" = Linux
    test "$(uname -m)" = x86_64
    work=$(mktemp -d ./.insi-review.XXXXXXXX)
    trap 'rm -f -- "$work/seed" "$work/header" "$work/layout" "$work/listing" "$work/out" "$work/err"; rmdir -- "$work"' 0

    tr 'a-f' 'A-F' < bootstrap/evaluator/linux-x86_64.hex |
        basenc --base16 --decode > "$work/seed"
    printf '%s  %s\n' '022888ffdaf33b72b89c5a3c9e70cae03c2d31a106515b26e08a81440ba3c6be' "$work/seed" |
        sha256sum --check --status
    test "$(wc -c < "$work/seed")" -eq 7527
    readelf -hW "$work/seed" > "$work/header"
    grep -Eq 'Class:[[:space:]]+ELF64$' "$work/header"
    grep -Eq 'Data:.*little endian$' "$work/header"
    grep -Eq 'Type:[[:space:]]+EXEC ' "$work/header"
    grep -Eq 'Machine:.*X86-64$' "$work/header"
    grep -Eq 'Entry point address:[[:space:]]+0x400100$' "$work/header"
    grep -Eq 'Start of program headers:[[:space:]]+64 ' "$work/header"
    grep -Eq 'Number of program headers:[[:space:]]+3$' "$work/header"
    grep -Eq 'Number of section headers:[[:space:]]+0$' "$work/header"

    readelf -lW "$work/seed" > "$work/layout"
    awk '$1 == "LOAD" || $1 == "GNU_STACK" { $1 = $1; print }' "$work/layout" > "$work/out"
    diff -u - "$work/out" <<'ELF_LAYOUT'
LOAD 0x000000 0x0000000000400000 0x0000000000400000 0x001d67 0x001d67 R E 0x1000
LOAD 0x000000 0x0000000000410000 0x0000000000410000 0x000000 0x003000 RW 0x1000
GNU_STACK 0x000000 0x0000000000000000 0x0000000000000000 0x000000 0x000000 RW 0x10
ELF_LAYOUT

    objdump -D -b binary -m i386:x86-64 --start-address=0x100 --stop-address=0x18f6 \
        "$work/seed" > "$work/listing"
    if grep -Eq '[[:space:]](sysenter|int|int1|int3)([[:space:]]|$)|\(bad\)' "$work/listing"; then
        exit 1
    fi
    awk '$NF == "syscall" { sub(/:$/, "", $1); print $1 }' "$work/listing" > "$work/out"
    printf '%s\n' 117 33d 367 | diff -u - "$work/out"

    chmod 700 "$work/seed"
    { cat bootstrap/evaluator/dense_row.insi
      printf '%s\n' '%%' 'dense_row_hundredths([125,-50,-100,75],[160,30],0)' 'dense_row_hundredths([125,-50,-100,75],[160,30],1)'
    } | "$work/seed" > "$work/out"
    printf '%s\n' 185 -137 | diff -u - "$work/out"
    if { cat bootstrap/evaluator/dense_row.insi
         printf '%s\n' '%%' 'dense_row_hundredths([125,-50,-100,75],[160,30],0)' 'dense_row_hundredths([125,-50,-100,75],[160,30],2)'
       } | "$work/seed" > "$work/out" 2> "$work/err"; then
        exit 1
    else
        test "$?" -eq 2
    fi
    test ! -s "$work/out"
    printf '%s\n' 'Row is outside the matrix.' | diff -u - "$work/err"
    printf '%s\n' 'Pinned ELF, layout, syscall sites, and dense row checks passed.'
)
```

On Linux x86-64 the block printed `Pinned ELF, layout, syscall sites, and dense row checks passed.` The separate
validation guide at the pinned commit (historical revision e35f5a2) printed `69 evaluator checks passed` against the same digest. Flipping a
hex digit in a scratch copy failed the checksum before execution. These
checks verify artifact identity, structure, and selected source behavior,
not every reachable execution path. A source-level rebuild still needs a reviewable and
deterministic encoding source and pinned tooling, without silently adding
another implementation language. Require two independent clean builds
with byte-identical output and the same behavior tests before claiming
reproducibility; run them in CI when an approved builder exists. There
is no production sandbox, memory-safety proof, or audited supply-chain
claim here. Use the current seed for local development.
