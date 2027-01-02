# Cooperative channel wait bridge

Concatenate `cooperative.insi`, `cooperative-channel.insi`, then
`cooperative-wait.insi`. These are caller-owned scalar-slot regions for
a **single serial dispatcher**, not threads, preemption or asynchronous I/O.
The table binds to one scheduler. It needs `4+4*capacity` words (maximum
1,028 words, 8,224 logical bytes), without dynamic allocation. It does
not create tasks or copy, consume or reserve messages.

- `coop_wait_words(capacity)`: reserved words for capacity 1…256, or -1.
- `coop_wait_init(base,scheduler)`: bind fresh disjoint table, 1 or -1.
- `coop_wait_send(base,token,channel)`, `coop_wait_recv`: inspect readiness
  of a currently dispatched running task. 0 means it was blocked and
  registered; 1 means ready and still running; -2 closed, -3 cancelled,
  -1 invalid. Negative or immediate results do not modify either table.
- `coop_wait_status(base,token)`: 0 pending, 1 ready, -2 closed, -3
  cancelled, -1 invalid/stale; task must be exactly the registered
  blocked generation. Does not wake or change channel.
- `coop_wait_wake_next(base)`: pump once, round-robin after last successful
  wake. Positive issued token (256…signed i64 max) means exactly that task
  was woken, not that a message was acquired. 0 means no actionable or stale
  entry; -2 means no actionable entry but at least one stale or invalid
  entry; -1 invalid table or transition. Healthy entries still progress
  when stale entries exist. The caller must recheck readiness.
- `coop_wait_release(base,token)`: explicit wake and remove exact
  registered blocked task (1), even if its channel is invalid or not
  ready; otherwise -1 without changes. No silent detach that strands
  a blocked task.
- `coop_wait_sweep(base)`: remove entries only when generation is stale
  or task is no longer blocked; returns count (including zero), or -1
  for invalid table/malformed row shape. Never wakes or changes tasks.
  A still-blocked task with an invalid channel is retained for explicit
  release or scheduler cancellation.

Reserve all participating regions for their lifetime; no external writes,
clearing or initialization while referenced. Do not directly wake or
reblock registered tasks; use release/pump. Direct cancellation/reaping
is allowed; sweep before reusing a row for a new wait. A token is relative
to its bound scheduler, not a globally unique identity across schedulers.
Channel replacement is unsupported because channels do not carry generations.
No fairness guarantee beyond the cyclic pump cursor; readiness can disappear
before a task runs. No auto-pump, reservation, blocking OS calls, or
cross-thread synchronization is provided.
