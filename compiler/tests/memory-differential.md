# Memory and arena differential properties

The independent memory oracle verifies observable output against immutable
integer tuples and binary byte strings. Unlike an arithmetic oracle or a
single arena sentinel, it checks **every element** of caller-owned vectors
after nested scoped functions have allocated and reclaimed many temporary
vectors. The test program is InsiLang. An independent mathematical model generated
and verified the fixed expected values using seed `0x1A511A`. The inputs
and outputs are now data fixtures, with no oracle program in the repository.
No reference compiler or third-party implementation is involved.

The fixture covers:

- Caller-owned vectors of sizes 1–256, including both terminal alternatives
  of an explicit `owned` function, scalar observations before a move, and
  an immutable borrowed alias after the move.
- Recursive scoped allocations with signed, varying initial values and
  strides, caller and child vectors live simultaneously, and 600 repeated
  calls with depths 0–4. Each frame observes its still-live vector again
  after its descendant has returned. The maximum case would require over
  a million allocated integer elements without reclamation, beyond the
  portable arena bound.
- Negative, exact upper-bound and valid first and last vector indices,
  zero-length vector indexing, and vector construction exceeding 256
  elements.
- Binary caller byte views with empty, full, interior and end-cursor slices
  up to the 65,536-byte portable input limit (6-byte header included).
  The complete byte view, including NULs and non-ASCII bytes, must survive
  repeated scoped integer allocations. Out-of-bounds slices must fail,
  never expose a partial result or emit the pre-fault output sentinel.

The native and optional WASI compilers must each emit identical code on two
consecutive compilations of the fixture. Each case then executes in a
fresh process or WASI instance and compares exit status, exact stdout and
empty stderr. The independent expected values do not rely on runtime
arena offsets, allocation strategy or generated machine code.

Run the direct release check with an already available WASI Preview 1
runner:

```sh
INSI_WASI_RUNNER=/path/to/wasi-run bash tools/release/check.sh --require-wasi
```

The [memory fixture table](differential-fixtures/memory.tsv) stores expected
exit status, a base64 input prefix, input payload offset and byte count,
a base64 stdout prefix, stdout payload offset and byte count, and a label.
A dash denotes an empty prefix. Each nonempty payload segment is copied
from the [binary payload data](differential-fixtures/memory-payloads.bin).
The payload file contains deterministic test bytes only, not executable
code; repeated byte strings are stored once to keep the fixture small.
The complete concatenated input and expected output match the independent
reference exactly.

The suite checks 149 cases per target, with 46 boundary refusals and two
deterministic compilation passes per target. It supplements the
compile-time ownership/provenance rejection suites and the WASI memory-page
tests. It does not prove unrestricted alias safety, parallel memory safety
or other compiler profiles.
