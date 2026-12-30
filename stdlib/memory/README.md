# Scoped scratch regions

Pass a checked scratch region from a writer to readers without using a heap or
changing the compiler. Add [scoped.insi](scoped.insi) before your application. The
[peak example](peak.insi) fills a sensor window, freezes it, passes a read-only handle
to a reducer, and closes the window.

| Call | Success | Rejected |
| --- | --- | --- |
| `region_open(slot, count)` | New mutable handle, initially zeroed; slot 0..3, count 0..64 | 0 (invalid size/slot, occupied slot, or exhausted generation) |
| `region_size(h)` | Element count, possibly zero | -1 |
| `region_live(h)`, `region_writable(h)` | 1 if live or live-and-writable respectively | 0 |
| `region_window(h, start, count)` | 1 for a contained half-open range; an empty range at the end is valid | 0 |
| `region_set(h, index, value)` | 1; store a signed 64-bit value | 0, no mutation |
| `region_write(h, start, values)` | 1; store the immutable integer view | 0, no mutation |
| `region_get(h, index)` | Signed 64-bit value, including both extremes | Fail with `invalid region read` on stderr, not a sentinel value |
| `region_freeze(h)` | New read-only handle to the same storage. All copies of the writer handle expire. | 0; a failed transition preserves the original state |
| `region_close(h)` | 1; revoke every copy of the current handle | 0, no mutation |

Each generation is positive and local to its slot. A close frees the slot but
does not reset its generation. Reopening advances the generation and clears
the new logical extent before use. Generation exhaustion never wraps; an
already-open region can still be closed. Closing does **not** securely erase a
region. Do not use these handles as security credentials or keep them across
invocations. A handle from an earlier invocation can have the same numeric
value as a new one.

**Storage contract.** Reserve scratch slots 65272..65535 for this module:
four disjoint blocks of 66 signed words (2,112 bytes of the existing VM
scratch space). Each block contains generation, phase/length, and 64
cells. Other libraries may accept caller-assigned scratch bases: they must
not overlap this reservation. Regions use no heap, vector allocation, dynamic
resizing or copying to freeze. An open zeroes O(count) words, a bulk write
is O(count); a single read/write, freeze or close is O(1). Input and output
buffers and compiler seeds are unchanged.

The writer may have aliases during its own phase; this API **does not enforce
unique ownership at compile time**. Frozen aliases can read but cannot write
through this API. Any valid alias may close a region. The caller owns scope
entry/exit; there are no automatic drops, concurrent writers or thread-safety
guarantees. The language still allows raw `get`/`put`; this module assumes
cooperating trusted code, not an isolation boundary. Do not accept serialized
handles from input. Keep its `region_` namespace private. The helper
`region_header` is not an accessor for application data.

Bulk stores validate the complete range before the first write, including
negative or extreme integers without computing an unchecked `start + count`.
This guarantee concerns **ordinary validation rejection**. It does not
provide rollback on process termination, fuel exhaustion, OS failure or
explicit writes by unrelated code. A failing `region_get` aborts before the
runtime drains staged stdout. It cannot retract external I/O already performed.

## Run the checks

From this directory, with a verified modular Linux `insic` on PATH:

```sh
work=$(mktemp -d)
cat scoped.insi tests.insi | insic > "$work/check"
chmod +x "$work/check"
"$work/check" </dev/null                       # OK
cat scoped.insi peak.insi | insic > "$work/peak"
chmod +x "$work/peak"
printf '\002\023\010\004' | "$work/peak" | od -An -tu1   # 19
```

See [target seeds](../../compiler/seeds/README.md) to build
for WASI. The same InsiLang source runs unmodified. A one-byte input to
`region-check` exercises rejection: zero attempts a read through the expired
writer, any other byte attempts an out-of-range read through the live reader.
Both must exit 2, write no stdout, and produce `invalid region read` + LF.
Normal checks enumerate 148,070 range decisions, signed extremes, generation
exhaustion, two-phase alias revocation, reopen-and-zero, disjoint slots,
empty regions and a rejected bulk store with unchanged prior contents.

[trace.insi](trace.insi) is a deterministic native conformance driver for
stateful differential tests; it is not linked into applications. See its
opcode comments. Local verification against an independent scalar model
exercised 1,000 synthetic scenarios (37,000 records) on Linux x64 and WASI.
Both targets also produced byte-identical repeated conformance builds per
target, not identical binaries across architectures. No claim about measured
RSS, timing, physical mobile devices or whole-language memory safety.
