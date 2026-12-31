# Memory and arena differential properties

The independent memory oracle verifies observable output against immutable
integer tuples and binary byte strings. Unlike an arithmetic oracle or a
single arena sentinel, it checks **every element** of caller-owned vectors
after nested scoped functions have allocated and reclaimed many temporary
vectors. The generated program is pure InsiLang; Python only generates
inputs and computes the expected outputs, with fixed seed `0x1A511A`.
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

Run directly with previously verified compiler binaries, without network
or GitHub runners:

```sh
python3 compiler/tests/test-memory-differential.py /path/to/insic-linux-x64
python3 compiler/tests/test-memory-differential.py /path/to/insic-linux-x64 /path/to/insic.wasm
```

The second command uses the existing bounded Node WASI Preview1 batch
executor shared with the expression oracle. Current suite: 149 cases per
target, with 46 expected boundary refusals and 2 deterministic compilation
passes per target. It supplements, rather than replaces, the compile-time
ownership/provenance rejection suites and the WASI memory-page tests. It
does not prove unrestricted alias safety, parallel memory safety or other
compiler profiles.
