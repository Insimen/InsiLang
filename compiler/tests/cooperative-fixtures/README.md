# Cooperative reference transcripts

Every scheduler, task group, result mailbox, timer, readiness-selector,
cooperative-message-channel and mixed-readiness test program is InsiLang source.
These nine fixture files contain only synthetic
binary operation inputs and the independently calculated expected output bytes.
They preserve the complete deterministic reference-model corpus.

Each line contains four pipe-separated fields: one-based transcript index,
operation count, base64 input, and base64 expected output. Each input operation
is a 25-byte record: one unsigned opcode byte and three signed 64-bit
big-endian arguments. Every operation has one expected output line. The existing
Bash adapter checks both record and transcript counts, then runs the compiled
InsiLang driver and compares its complete stdout byte-for-byte. Nonzero status
or any stderr fails the test. The separate compiled InsiLang guard tests still
run before transcript replay.

| Suite | Exact operation results | Transcripts |
| --- | ---: | ---: |
| Scheduler | 24,481 | 27 |
| Result mailbox | 32,546 | 32 |
| Task group | 21,145 | 26 |
| Task group cancellation | 3,455 | 25 |
| Logical timer | 21,294 | 26 |
| Readiness selector | 22,277 | 26 |
| Cooperative message channel | 2,596 | 4 |
| Mixed readiness selector | 2,291 | 4 |
| Cooperative wait bridge | 9,591 | 10 |
| Total | 139,676 | 180 |

The data includes the existing invalid handle, stale token, bounds, saturation,
signed integer extrema, cancellation, fairness, and reuse checks. The fixed
corpus does not generate fresh randomized traces at replay time. No Python or
in-process JavaScript batch host is required. The WASI adapter uses the supplied
runner for each complete transcript, so every transcript begins in a new guest.


The task-group cancellation corpus adds exact before/after snapshots of
overlapping groups, shuffled member state, stale generations, reuse,
invalid and late additions, idempotent cancellation, empty groups and
subsequent reset. A separate independently authored reference model
planned cancellation from a complete pre-call snapshot before writing
any state. The deterministic transcript corpus is inert data only.

The cooperative message channel corpus uses an independent deque model and
separate raw-slot assertions. It checks signed payloads (including status
values and signed endpoints), full/empty, wrapped FIFO order, close/drain,
cancel, output preservation, invalid regions, a 256-message channel ending
at slot 65535, and two disjoint channels. The pure guard fixture separately
checks corrupted header refusal and explicit cooperative task block/wake
coordination. The fixed channel fixture SHA-256 is
`b094cd3076264554d0b01ebda9e75387d044f9a826d5766f5db164a4e84c7332`.

The mixed-readiness corpus uses independent task, mailbox, deque and watch-list
models. It exercises task/result/channel composition, snapshots of the selector
header and watch rows, fair rotation, closed/drained/cancelled notifications,
stale task references, reset, duplicate/full/invalid registration, signed payload
values, and maximum selector capacity at slot 65535. The pure guard additionally
checks incompatible marker refusal, overlap and caller-explicit block/wake and
consumption, including channel-capacity mismatch made stale. Fixture SHA-256:
`f9d14339244f0022824cb1cdc7a00ec136cec1d0a380159a300f746fe6424b42`.
