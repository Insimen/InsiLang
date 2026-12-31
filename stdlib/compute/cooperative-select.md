# Caller-polled cooperative readiness selection

`cooperative-select.insi` records a finite set of watches over ordinary
[cooperative tasks](cooperative.md) and [task result mailboxes](cooperative-results.md).
A caller can poll all watches in stable rotating order and obtain a
ready watch without consuming a result or changing a task.

Include `cooperative.insi` and `cooperative-results.insi` before the
selector. This module is pure InsiLang and uses only caller-owned scalar
storage. It is not a blocking select, task dispatcher, event loop,
thread synchronization primitive, OS poll, network service, or
autonomous executor. The application owns every decision that follows
a returned watch.

## Storage and watch lifecycle

Reserve `coop_select_words(capacity)` exclusive consecutive scalar
slots. Capacity is 1–256; the maximum table uses 772 words (6,176
logical bytes). The first slot must initially be zero. Reinitializing
an existing selector rejects the operation. The selector must be
disjoint from scheduler, mailbox, and other caller state. Registration
checks overlap with the referenced scheduler and mailbox; the caller
is responsible for all other regions.

A watch has a kind, referenced table base, and exact task generation
token. Kind 1 monitors ready tasks (scheduler state 1), kind 2 monitors
terminal tasks (completed or cancelled), and kind 3 monitors a published
mailbox result. The same task can have different watch kinds, but
duplicate kind/base/token registration is rejected.

Watch indices are one-based and stable within the current membership
epoch. The caller may append more watches until capacity, or reset the
entire list. Reset does not reset any referenced table or mutate a task.
Discard all previous watch indices after reset; they are not
generation handles. Each watched task token is generation-tagged
by its original scheduler. Do not move task tokens between unrelated
schedulers or reset a scheduler/mailbox while its watches are retained.

A reaped task's old token is stale, even if its row is reused.
A completed task monitored for ready state is valid but not ready;
terminal and result watches provide the other observations. A taken
mailbox result is valid but no longer ready. Stale references do not
block polling of other healthy ready watches.

## Public API

| Operation | Result |
| --- | --- |
| `coop_select_words(capacity)` | Required scalar words, or −1 for invalid capacity |
| `coop_select_init(base,capacity)` | 1 for a fresh selector, else −1 |
| `coop_select_watch_ready(base,scheduler,token)` | Register ready-task watch; positive watch index, 0 full, −1 invalid |
| `coop_select_watch_terminal(base,scheduler,token)` | Register terminal-task watch, same return contract |
| `coop_select_watch_result(base,mailbox,token)` | Register published-result watch, same return contract |
| `coop_select_size(base)` | Number of watches, or −1 |
| `coop_select_kind(base,watch)` | 1 ready-task, 2 terminal-task, 3 mailbox-result; −1 invalid watch |
| `coop_select_base(base,watch)` | Referenced scheduler/mailbox base, or −1 |
| `coop_select_token(base,watch)` | Exact task token, or −1 |
| `coop_select_status(base,watch)` | 1 ready, 0 not ready, −1 stale/invalid |
| `coop_select_ready_count(base)` | Count ready watches, or −1 invalid selector |
| `coop_select_stale_count(base)` | Count stale watches, or −1 invalid selector |
| `coop_select_poll(base)` | Next ready watch index; 0 if none and no stale; −2 if none but stale references exist; −1 invalid selector |
| `coop_select_reset(base)` | Explicitly abandon all watches; 1 success or −1 invalid selector |

Each successful poll moves only the selector cursor. Starting after the
previous successful watch, it scans through the finite list and wraps.
For a fixed list, any continuously ready watch is selected within one
full rotation of successful polls. Repeated polling of a ready result
does not consume it, and polling a ready task does not mark it running.
A result may appear again until the caller consumes it. If no watches
are ready, the cursor is unchanged. Status/count queries are
nonmutating and do not affect ordering.

Registration, count, poll and reset use bounded scans at most the
configured capacity. Field accessors and individual status are
constant-time. The application must call the selector serially.
The functions listed above are the supported public API.

## Example

With native I/O, scheduler, mailbox, and selector:

```insi
fn main(n)
    let scheduler=coop_init(0,1)
    let mailbox=coop_result_init(100,0)
    let selector=coop_select_init(200,2)
    let task=coop_spawn(0)
    let noticed=coop_select_watch_result(200,100,task)
    let active=coop_next(0)
    let published=coop_result_complete(100,active,42)
    let found=coop_select_poll(200)
    let token=coop_select_token(200,found)
    let taken=coop_result_take(100,token,300)
    if scheduler==1 && mailbox==1 && selector==1 && published==1 && noticed==found && taken==1
        write_lf(write_int(0,get(300)))
    else
        fail "Unexpected readiness state."
```

This prints `42` followed by a line feed. Consumption is explicit:
polling did not remove the mailbox result.

## Verification

```sh
bash compiler/tests/test-cooperative-select.sh "$INSIC_NATIVE"
INSI_TEST_WASI_BATCH=1 bash compiler/tests/test-cooperative-select.sh "$WASI_RUNNER" "$INSIC_WASM"
```

The independent model checks 22,277 ordinary scheduler/mailbox/selector
operations over 26 transcripts, including multi-table watches, stable
round-robin fairness, no consumption or task changes, stale task
generations, full/duplicate/watch bounds, reset and randomized operations.
Separate guards cover a 256-entry selector ending at slot 65535,
two complete fairness rotations and exact mailbox consumption semantics.
