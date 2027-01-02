# Ordered cooperative logical timers

`cooperative-timer.insi` adds bounded one-shot timer notifications
for tasks in the [portable cooperative scheduler](cooperative.md).
Unlike the scheduler's built-in sleeping-task scan, it delivers one
notification at a time in **earliest-deadline order**, with registration
order breaking ties.

This is a local, serial, caller-driven timer table. It performs no
task execution, automatic task wakeup, OS timer, real clock lookup,
thread, network I/O, blocking wait or autonomous action. The caller
supplies a nondecreasing logical tick and decides what to do when a
notification is returned.

## Storage and lifecycle

Include `cooperative.insi` before `cooperative-timer.insi`. Reserve
`coop_timer_words(capacity)` exclusive consecutive scalar slots. Capacity
is 1–256. The maximum table uses 1,285 words (10,280 logical bytes).
The first word must initially be zero. It must be disjoint from the
associated scheduler, any mailbox or task group, and other caller
state. The API checks its own range and overlap with its bound
scheduler; the caller controls all other reservations.

A timer ticket is a positive signed integer encoding a row generation
and index. Pair tickets with their timer table and task tokens with
their scheduler. Timer rows are not reused until explicitly reaped.
Old tickets cannot address new generations. A row whose generation
reaches its signed limit is permanently retired when reaped.
Registration sequence is also checked and never wraps; an exhausted
sequence refuses new registrations. The API does not reset a live
table. To replace a table, discard all its tickets and clear the
entire caller-owned region before creating a new one.

The timer clock is independent of the scheduler's clock. A caller can
advance both with the same logical value if desired, but entering
a new timer tick does not change scheduler time or task state. A past
or current deadline is immediately due.

## Public API

| Operation | Result |
| --- | --- |
| `coop_timer_words(capacity)` | Required scalar words, or −1 on invalid capacity |
| `coop_timer_init(base,scheduler,capacity)` | 1 for a fresh table, else −1 |
| `coop_timer_now(base)` | Current nonnegative logical tick, or −1 |
| `coop_timer_advance(base,now)` | 1 on equal/forward tick, −1 on backward/invalid tick |
| `coop_timer_schedule(base,task,deadline)` | New ticket; 0 on full/retired rows or sequence exhaustion; −1 invalid task/deadline, duplicate or table |
| `coop_timer_state(base,ticket)` | 1 armed, 2 delivered, 3 cancelled, 4 stale, or −1 invalid ticket |
| `coop_timer_task(base,ticket)` | Exact associated task token, or −1 |
| `coop_timer_deadline(base,ticket)` | Original nonnegative deadline, or −1 |
| `coop_timer_ready(base,ticket)` | 1 for armed, live and due; 0 for future or terminal/stale; −1 invalid |
| `coop_timer_due_count(base)` | Count armed, live, due notifications, or −1 |
| `coop_timer_peek(base)` | Earliest armed live ticket (future or due), 0 if none, −1 invalid table |
| `coop_timer_wait_ticks(base)` | Nonnegative ticks until that ticket is due (0 already due), −2 if no armed live ticket, −1 invalid table |
| `coop_timer_next(base)` | Earliest live due ticket and mark delivered; 0 if none; −1 invalid table |
| `coop_timer_cancel(base,ticket)` | Armed live → cancelled, 1 success or −1 invalid transition |
| `coop_timer_reap(base,ticket)` | Clear delivered/cancelled/stale row; 1 success or −1 invalid transition |

Only pending scheduler tasks (ready, running, blocked or sleeping) can
be registered; negative deadlines and duplicate armed notifications
for the same task in a table are rejected. A task may later become
completed, cancelled or reaped. Its armed timer becomes **stale** and
is never delivered, even if the scheduler row is reused. Stale status is
computed from the exact task generation rather than auto-reaping it.
Delivered and cancelled tickets remain terminal until reaped.

Peek and wait-ticks are read-only planning queries. They use the same
deadline and registration-order priority as delivery, but include future
notifications. Stale, delivered and cancelled rows never participate.
The tick delta is computed only when the nonnegative deadline exceeds
the current nonnegative tick, so even the maximum signed deadline is
handled without overflow. Neither query reads a real clock, waits,
advances time, reserves a ticket or mutates the scheduler or timer table.
After the caller changes state, a prior peek result may no longer be
eligible and must be queried again. No extra storage is required.

Delivery changes only timer state. It does not call a task, change
scheduler state or promise the task is still blocked; the caller may
check current state and explicitly wake it. Cancel removes only the
notification, not its task. The caller may register a new notification
after cancelling or delivering one, subject to capacity and lifecycle.
Operations are serial and only the listed APIs are public.

Initialization, registration, due-count, peek, wait-ticks and next-delivery scan at most
the capacity. Other operations are constant-time. No dynamic
allocation or external library is used.

## Example

With native I/O, the scheduler, and timer modules:

```insi
fn main(n)
    let scheduler=coop_init(0,1)
    let timers=coop_timer_init(100,0,1)
    let task=coop_spawn(0)
    let active=coop_next(0)
    let blocked=coop_block(0,active)
    let ticket=coop_timer_schedule(100,task,5)
    let advanced=coop_timer_advance(100,5)
    let delivered=coop_timer_next(100)
    let still_blocked=coop_state(0,task)
    let awake=coop_wake(0,coop_timer_task(100,delivered))
    let reaped=coop_timer_reap(100,ticket)
    if scheduler==1 && timers==1 && blocked==1 && advanced==1 && delivered==ticket && still_blocked==3 && awake==1 && reaped==1
        write_lf(write_int(0,coop_next(0)))
    else
        fail "Unexpected logical timer state."
```

The output is `256` and a line feed. The wake is explicit; no timer
operation executes or schedules a task automatically.

## Verify

```sh
bash compiler/tests/test-cooperative-timer.sh "$INSIC_NATIVE"
bash compiler/tests/test-cooperative-timer.sh "$WASI_RUNNER" "$INSIC_WASM"
```

The independent fixture corpus checks 21,294 scheduler/timer operations over
26 transcripts: deadline ordering, FIFO ties after row reuse,
explicit task wakeup, cancellation, stale generations, monotonic ticks,
capacity and signed bounds, multiple disjoint tables and randomized
ordinary transitions. Separate guards cover a 256-entry timer table
ending at scalar slot 65535, adjacent storage, row retirement and
registration-sequence exhaustion. Read-only planning guards additionally
check future/due/empty/invalid results, cancellation/staleness, FIFO ties
across row reuse, maximum signed tick and ticket generation, the entire 256-entry table and
every reserved scheduler/timer word before and after queries. The native and WASI targets run the
same corpus.
