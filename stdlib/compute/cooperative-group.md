# Portable cooperative task groups

`cooperative-group.insi` records an explicit list of task tokens from one
[cooperative scheduler](cooperative.md). The caller can seal the list,
snapshot member states, and determine whether every member is terminal.
This is a **join-readiness query**, not a blocking join, task executor,
OS-thread primitive, async runtime, or network service.

Include `cooperative.insi` first. The group is usable independently of
the optional [task result mailbox](cooperative-results.md); it does not
read, consume, publish, discard, or reap mailbox results.

## Storage and task references

Reserve `coop_group_words(capacity)` exclusive consecutive scalar words.
Capacity is 1–256 and cannot exceed the associated scheduler's capacity.
The first slot must initially be zero; initializing an existing group
is rejected. The group and scheduler must be disjoint, as must any
mailbox or unrelated scratch region. The maximum group uses 261 words,
or 2,088 logical bytes. It allocates no vectors or heap storage.

Task tokens are exact scheduler-relative generation handles. Only live
tokens of the associated scheduler can be added. Duplicate membership
is rejected. A task may belong to several disjoint groups, but tokens
must never be moved between unrelated schedulers. The application must
not mutate reserved storage or call these serial APIs concurrently.

## Public API

| Call | Behavior |
| --- | --- |
| `coop_group_words(capacity)` | Required scalar words (5 + capacity), or −1 for invalid capacity |
| `coop_group_init(base,scheduler,capacity)` | Initialize a fresh group, or return −1 |
| `coop_group_add(base,token)` | Add a valid nonduplicate token before sealing: 1 success, 0 full, −1 invalid |
| `coop_group_size(base)` | Number of members, or −1 |
| `coop_group_member(base,index)` | Exact token at zero-based membership index, or −1 |
| `coop_group_seal(base)` | Seal membership; idempotent, 1 success or −1 invalid group |
| `coop_group_cancel(base)` | Atomically seal and cancel pending members: count newly cancelled (0 if none), or −1 without any state changes |
| `coop_group_snapshot(base)` | Nonnegative packed snapshot of member states and sealed flag, or −1 |
| `coop_group_pending(snapshot)` | Count ready, running, blocked or sleeping members |
| `coop_group_completed(snapshot)` | Count completed members |
| `coop_group_cancelled(snapshot)` | Count cancelled members |
| `coop_group_stale(snapshot)` | Count references invalidated by scheduler reaping/reuse |
| `coop_group_sealed(snapshot)` | 1 if sealed, 0 otherwise |
| `coop_group_ready(snapshot)` | 1 sealed and every member terminal; 0 not ready; −1 invalid snapshot or any stale member |
| `coop_group_join_ready(base)` | Same readiness result from the group's current snapshot |
| `coop_group_reset(base,discard)` | Clear membership and unseal; discard=0 requires join-ready, discard=1 explicitly abandons the list. 1 success or −1 invalid. |

Every snapshot field accessor returns −1 for an invalid packed snapshot.
A valid snapshot is a value, not a capability, and remains unchanged
after later task transitions. It represents pending/completed/cancelled/
stale counts from one serial scan. Packing uses base-257 count digits
with a separate high sealed field; use the accessors rather than
depending on this representation.

A group is not join-ready before sealing, even if all tasks happen to
be complete. An empty sealed group is join-ready. Cancellation counts
as a terminal state, not a successful result. A stale member is never
silently treated as completed or cancelled: it makes readiness return
−1 until the caller explicitly discards the group's membership. This
also protects against mistaking a reused row's new task for the old
generation.

The caller controls task execution, cancellation, timer advancement,
result handling and reaping through the existing APIs. If a group
needs to observe completion, do not reap its members until after the
join-ready query. With a mailbox, take or copy task results separately;
consuming a result does not change the corresponding task's completed
state. If needed, reset the group after observing readiness, then reap
members with the scheduler or mailbox. Reset never mutates tasks.

Initialization, adding a member (duplicate scan), and snapshot/reset
are bounded by the group capacity. Member lookup, sealing, size, and
snapshot field decoding are constant-time. No clock, preemption,
thread synchronization, or autonomous dispatch is provided.

## Example

With the scheduler and native I/O modules included:

```insi
fn main(n)
    let scheduler=coop_init(0,2)
    let group=coop_group_init(100,0,2)
    let first=coop_spawn(0)
    let second=coop_spawn(0)
    let a=coop_group_add(100,first)
    let b=coop_group_add(100,second)
    let sealed=coop_group_seal(100)
    let finished=coop_complete(0,coop_next(0))
    let cancelled=coop_cancel(0,second)
    let snapshot=coop_group_snapshot(100)
    if scheduler==1 && group==1 && a==1 && b==1 && sealed==1 && finished==1 && cancelled==1 && coop_group_ready(snapshot)==1
        write_lf(write_ints(0,[coop_group_completed(snapshot),coop_group_cancelled(snapshot)]))
    else
        fail "Unexpected task group state."
```

The output is `1,1` and a line feed. In a real application, the
dispatcher performs each selected task's work before marking it
complete.

## Verification

```sh
bash compiler/tests/test-cooperative-group.sh "$INSIC_NATIVE"
bash compiler/tests/test-cooperative-group.sh "$WASI_RUNNER" "$INSIC_WASM"
```

The independent Python model verifies 21,145 scheduler/group operations
across 26 transcripts, including explicit membership, duplicate/full
groups, ordinary state transitions, stale generations, sealed/reset
lifecycle, signed bounds and randomized scheduler/group pairs. Separate
guards cover the maximum 256-task group ending at slot 65535 and
composition with a real result mailbox. Existing scheduler and mailbox
oracles remain separate regression tests.


## Group cancellation

`coop_group_cancel(base)` performs a complete serial validation pass before
writing any scheduler or group state. The group must belong to a valid
scheduler, each member must still be its exact live generation token, no
member may be duplicated, and the scheduler's active token must identify
its running task. A stale, invalid or inconsistent group is rejected with
−1; membership, seal state and all scheduler/task fields remain untouched.

On success the membership becomes sealed, ready/running/blocked/sleeping
members become cancelled through the ordinary scheduler cancellation
operation, and completed or already-cancelled members retain their state.
The return is the number newly cancelled, including zero for an empty or
already-terminal group. Repeating cancellation while the exact tokens
remain live is idempotent. New membership is refused after success.

A running member is logically cancelled and releases the scheduler's
active token; this operation does **not** interrupt or preempt executing
code. The caller must be the serial dispatcher, not a concurrent worker.
An active nonmember, unrelated task state, round-robin cursor, logical
clock, and existing mailbox values are unchanged. If another group
references one of the same tasks, its later snapshot reflects cancellation.
No result is read, discarded, published or reaped. Validation uses bounded
quadratic duplicate detection (at most 32,640 comparisons for 256 members),
no allocation, and no extra reserved words.
