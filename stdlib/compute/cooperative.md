# Portable cooperative task scheduling

`cooperative.insi` implements a bounded task-state table for a
**single serial dispatcher**. It is useful when a program can split work
into explicit steps and decide when each task is ready to run again.
It does not implement OS threads, parallel execution, fibers, stack
suspension, async I/O, forced cancellation, wall-clock timers, or a
language-level async/await feature.

Include the module before your application. It uses only ordinary
InsiLang integer calculations and checked scalar slots. There are no
vector allocations and no external dependencies.

## Table and handles

Reserve exclusive consecutive scalar slots at `base` with room for
`coop_words(capacity)` words. Capacity is 1 through 256. The first
slot must initially be zero; initialization rejects an already initialized
table. The caller must not mutate the reserved words, share them with
other modules, or call the scheduler concurrently. Distinct tables may
occupy disjoint regions. The maximum table uses 773 words (6,184 bytes of
logical scalar storage); the portable runtime retains its normal fixed
workspace.

A task token is a positive signed integer, encoding a per-row generation
and row index. Pair it with the table base: tokens are not globally unique
across tables. A reaped token is invalid, even when the same row is later
reused, because its generation changes. Rows whose generation reaches
the signed-token limit are retired when reaped, not wrapped. The table
is deliberately not reset by its API. If the application discards and
clears an entire table region, it must also discard every previous token.

## Public operations

Unless stated otherwise, a successful transition returns 1; invalid
arguments, invalid table or invalid state transitions return −1 without
mutating the table. The functions below are the supported public API;
internal helpers assume validated indices and state.

| Operation | Behavior |
| --- | --- |
| `coop_words(capacity)` | Required scalar words, or −1 for invalid capacity |
| `coop_init(base,capacity)` | Initialize a fresh table, logical time 0 |
| `coop_spawn(base)` | Create ready task, return token; 0 if no eligible free row |
| `coop_next(base)` | Select ready task in round-robin order, mark running and return token; 0 if none; −1 while another task is running |
| `coop_state(base,token)` | State number, or −1 for an invalid/reaped token |
| `coop_yield(base,token)` | Running → ready |
| `coop_block(base,token)` | Running → blocked |
| `coop_wake(base,token)` | Blocked → ready |
| `coop_sleep_until(base,token,deadline)` | Running → sleeping if deadline is in the future; otherwise running → ready; negative deadline invalid |
| `coop_complete(base,token)` | Running → completed |
| `coop_cancel(base,token)` | Ready/running/blocked/sleeping → cancelled; releases running state if applicable |
| `coop_reap(base,token)` | Completed/cancelled → free; old handle invalidated |
| `coop_advance(base,now)` | Set nondecreasing logical tick; wake every due sleeper, return count newly ready |
| `coop_now(base)` | Current logical tick, or −1 if invalid table |

The state numbers are 1 ready, 2 running, 3 blocked, 4 sleeping,
5 completed, and 6 cancelled. Free rows (state 0) do not have valid
tokens. Cancellation does not interrupt executing code: the caller can
cancel a running task only after regaining control from its step.
Terminal tasks remain visible until explicitly reaped. For signed results
published at completion, one-shot consumption and unread-result protection,
use the optional [task result mailbox](cooperative-results.md). For explicit bounded
join-readiness over multiple task tokens, use [task
groups](cooperative-group.md). For caller-polled readiness across multiple tasks
and result mailboxes, use [readiness
selection](cooperative-select.md).

Each dispatch scans from the row after the previous selected task and
wraps around. If a task remains ready, it is selected within one full
rotation, provided the caller keeps dispatching and every step returns.
Spawn, dispatch and clock advancement scan at most the configured
capacity. The remaining public operations are constant-time. Logical
ticks are any nonnegative signed 64-bit units chosen by the caller.
The library neither measures real time nor advances it automatically.
Several tasks due at the same tick become ready together; dispatch
still follows round-robin order, not a priority or deadline queue. For one-shot notifications in
earliest-deadline and registration order, use the optional
[logical timer table](cooperative-timer.md).

## Example

```insi
fn main(n)
    let initialized=coop_init(0,2)
    let first=coop_spawn(0)
    let second=coop_spawn(0)
    let active=coop_next(0)
    let sleeping=coop_sleep_until(0,active,5)
    let other=coop_next(0)
    let completed=coop_complete(0,other)
    let woken=coop_advance(0,5)
    let resumed=coop_next(0)
    if initialized==1 && sleeping==1 && completed==1 && woken==1 && resumed==first && other==second
        0
    else
        fail "Unexpected cooperative state."
```

The application owns task-specific data, executes each selected step,
handles failure, and decides which transition to call. The module does
not catch exceptions or guarantee that arbitrary application code
returns. Use [parallel range jobs](README.md) and [worker channels](channel.md)
for the separate Linux x64 server worker model.

## Tests

```sh
bash compiler/tests/test-cooperative.sh "$INSIC_NATIVE"
INSI_TEST_WASI_BATCH=1 bash compiler/tests/test-cooperative.sh "$WASI_RUNNER" "$INSIC_WASM"
```

The independent Python model checks 24,481 state-machine operations
across 27 transcripts. Cases include multiple disjoint tables,
round-robin fairness, ready saturation, sleep/wake ordering, blocked
tasks, cancellation, reaping, token reuse, invalid calls and signed
integer bounds. A separate guard exercises the largest table ending
exactly at slot 65535, preserves an adjacent sentinel, rejects
reinitialization, and confirms retirement of a row at the largest
signed token. Native and WASI use the same test corpus.
