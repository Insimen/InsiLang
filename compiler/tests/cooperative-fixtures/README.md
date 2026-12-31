# Cooperative reference transcripts

Every scheduler, task group, result mailbox, timer and readiness-selector test
program is InsiLang source. These six fixture files contain only synthetic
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
| Total | 125,198 | 162 |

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
