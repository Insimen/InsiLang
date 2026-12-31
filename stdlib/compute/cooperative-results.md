# Cooperative task results

`cooperative-results.insi` adds a bounded, optional mailbox for completed
tasks in the [portable cooperative scheduler](cooperative.md). Include
`cooperative.insi` before `cooperative-results.insi`. The dispatcher
may publish one signed 64-bit result when completing a task; another
step can inspect whether a result exists, copy it, consume it once, or
discard it explicitly at reaping.

This module is pure InsiLang. It does not launch a worker, wait for a
task, provide an OS channel, synchronize threads, perform network I/O,
or transfer arbitrary objects. It is designed for one **serial
cooperative dispatcher**, with the same limitations as the scheduler.

## Storage and lifecycle

The application initializes its task scheduler, then reserves a disjoint
mailbox region of `coop_result_words(capacity)` exclusive scalar words.
Capacity is inherited from the scheduler (1–256). The mailbox's first
word must be zero. The maximum mailbox uses 515 words, or 4,120 logical
bytes, in addition to the existing scheduler. The fixed runtime
workspace remains unchanged. No vector allocation or heap is required.

Use one mailbox per scheduler. This binding is a caller invariant;
independently created mailboxes are not a distributed registry. Task
tokens are relative to their associated scheduler, not globally
unique. Do not move them between unrelated tables. The scheduler
and mailbox must remain initialized and disjoint, with no external
writes or concurrent calls. The API does not reset either region.
When the application discards and clears a scheduler, it must discard
its mailbox and all previous tokens as well. Reinitializing a live
mailbox is rejected.

Each row records the exact task generation token with its result.
A stale token cannot read a result after task reaping or row reuse.
Ordinary scheduler cancellation or completion without publication
creates no result. A task completed through the mailbox cannot publish
again, because it is no longer running.

## Public API

| Call | Result |
| --- | --- |
| `coop_result_words(capacity)` | 3 + 2 × capacity scalar words, or −1 for invalid capacity |
| `coop_result_init(base,scheduler)` | 1 for a fresh mailbox bound to an initialized scheduler, else −1 |
| `coop_result_status(base,token)` | 1 if a result exists, 0 for live task without a result (including consumed result), −1 for invalid/reaped token or table |
| `coop_result_complete(base,token,value)` | 1 to complete the scheduler's currently running task and publish the entire signed value, else −1 |
| `coop_result_copy(base,token,out)` | 1 and write the value to caller slot `out` without consuming it; 0 if unavailable; −1 on invalid table, token or output slot |
| `coop_result_take(base,token,out)` | Same status as copy; on success consume and clear the stored result |
| `coop_result_reap(base,token,discard)` | Reap a terminal task and clear its result metadata. `discard` must be 0 or 1. A still-unread result returns −1 unless discard is 1. |

All signed 64-bit values, including 0, −1 and the signed endpoints, are
valid payloads. Status is separate from the payload. On failure or
unavailability, copy/take do not change the output slot or mailbox.
The caller owns `out`, which must be in 0–65535 and outside both the
associated scheduler and mailbox. The library checks those two ranges
but cannot know about the application's unrelated scratch reservations.

The scheduler's `coop_state` distinguishes a running/blocked task
from a completed task whose result has already been taken. The
mailbox deliberately does not block or automatically wake another task.
Use the existing explicit scheduler transitions for coordination.

Always use `coop_result_reap` on a task whose result matters. Calling
the plain scheduler's `coop_reap` directly explicitly abandons any
unread result and bypasses the mailbox's discard policy. Even in that
case, stale result bytes cannot be obtained through the mailbox API,
because it checks the current task generation and completed state.
Terminal metadata is cleared by coordinated reaping, and a successful
take clears its stored value. This is not a secure-erasure API.

The operations listed above are the supported public API; internal
helpers assume validated arguments. Initialization is proportional to
capacity; every other operation is constant-time.

## Example

```insi
fn main(n)
    let scheduler=coop_init(0,2)
    let mailbox=coop_result_init(100,0)
    let task=coop_spawn(0)
    let active=coop_next(0)
    let done=coop_result_complete(100,active,-42)
    let taken=coop_result_take(100,task,99)
    let reaped=coop_result_reap(100,task,0)
    if scheduler==1 && mailbox==1 && done==1 && taken==1 && reaped==1
        write_lf(write_int(0,get(99)))
    else
        fail "Unexpected task result state."
```

With `stdlib/native/io.insi`, this prints `-42` and a line feed.

## Verification

```sh
bash compiler/tests/test-cooperative-results.sh "$INSIC_NATIVE"
INSI_TEST_WASI_BATCH=1 bash compiler/tests/test-cooperative-results.sh "$WASI_RUNNER" "$INSIC_WASM"
```

The independent Python oracle checks 32,546 scheduler/result operations
across 32 transcripts, including signed payloads and sentinels,
pending/terminal/cancelled states, copy/take, unread-result discard
policy, stale generations, overlapping or invalid regions, two
disjoint mailbox/scheduler pairs, and randomized task transitions.
A separate guard uses a 256-task mailbox ending at slot 65535 and
checks an adjacent output slot. The unchanged cooperative scheduler
oracle (24,481 operations per backend) also runs as regression evidence.
