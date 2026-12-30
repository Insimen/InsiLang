# Checked buffer profile

Use this optional **build-time** profile to turn a restricted buffer program into
ordinary InsiLang. It supports read-only helpers and limited nested two-arm branches.
[checker.insi](checker.insi) compiles the profile; the generated program calls
[support.insi](support.insi) and the [scoped region library](../README.md). The normal
frontend and bootstrap seeds do not change. `insic` does not accept the profile
directly.

```
input raw 4
move raw edit
set edit 2 33
freeze edit samples
share samples second
close samples
emit second 0
emit second 2
close second
```

Input `ABCD` yields `A!`. Adding `set samples 0 65` after closing
`samples` is rejected when compiling the profile. Omitting the close but
writing via `samples` is also rejected: it is a read-only name.

| Form | Compile-time meaning |
| --- | --- |
| `open NAME CAP` | New, zero-filled, uniquely named writer. CAP is a fixed 0..64 byte window. |
| `input NAME CAP` | Same, initialized from the invocation's entire input. The generated program checks exact input length at runtime. |
| `set W INDEX BYTE` | Write through a live writer. Constant INDEX must designate an element, BYTE is 0..255. |
| `emit NAME INDEX` | Stage one byte from a live writer or reader; the same index check applies. |
| `move NAME NEW` | Consume the old name; preserve the unique writer or reader role under a fresh name. No runtime copy. |
| `freeze W NEW` | Consume the writer and create a reader without copying; no transition back to writing. |
| `share R NEW` | Create an additional reader name; cannot duplicate a writer. No runtime copy. |
| `close NAME` | Consume that name. Only the final reader releases its underlying slot. All live names must close. |
| `if NAME INDEX BYTE` | Read one byte from a live writer or reader and enter exactly one arm at runtime. The index and literal byte are checked when compiling. |
| `else` | Introduce the required alternative arm at the same margin as `if`. Both arms are checked even if only one can run. |
| `reader NAME WIDTH` | Declare a named read-only helper before the program. Its one indented return reads within a fixed 1..64-byte prefix. |
| `inspect READER NAME` | Borrow a live buffer prefix for the helper call and stage the returned byte. The caller retains ownership. |

Names consist of lowercase ASCII letters, digits and underscores, beginning
with a letter (max 24 bytes); a spelling may be bound only once. Token
separators are spaces, tabs, or carriage returns; `//` starts a comment.
Decimal operands are unsigned, at most three digits. No implicit allocations,
raw arithmetic, loops, raw scratch access, foreign calls, or implicit
drops. The build-time linear scan accepts up to 8,192 bytes, 128 physical
lines, 192 non-LF bytes per line, 128 bindings, and four simultaneously
allocated regions (read-only sharing consumes no extra region). These caps
are intentional profile constraints, not limits of general InsiLang. The checker
also caps generated operation functions at 224, excluding library functions
and the tail/entry pair: a decision needs four, a runtime operation one, and
a move or other compile-time-only handoff none. Each declared reader
also costs one function. Excess is rejected before
emitting source, even if the source still meets its line budget.

## Decisions

Indent each arm by four spaces relative to its `if`. Align its `else`
with that `if`. A dedent after the `else` arm (or end of file) joins the
arms from innermost outward; no `end`, braces, or semicolons are needed.
The alternative is required, even when empty. Blank lines and comments
do not end an arm. Up to four decisions may be open simultaneously;
sequential decisions are also allowed.

```text
input choice 1
open result 1
if choice 0 65
    set result 0 89
else
    set result 0 78
emit result 0
close result
close choice
```

The same compiled [example](decision.buffer.insi) yields `Y` on `A`
and `N` on `B`. The [nested example](nested.buffer.insi) counts how many
of its four input bytes match the prefix `ABCD`: `ABCD` gives `4`,
`ABCX` gives `3`, and `XBCD` gives `0`. The selected arm is evaluated once. Buffer **contents**
can differ across arms. At the join, every incoming name must either
remain live in the same mode on both paths or be consumed on both paths.
This compares individual names, not just a live-region or reader count.
A name created in an arm must be explicitly consumed within that arm;
its spelling cannot be reused elsewhere. Names, slots, and widths of
incoming bindings are immutable in the checker, so the equal-mode test
also preserves their exact origin and capacity. Each decision tracks
its own incoming state. A buffer created in an outer arm may cross an
inner join if both inner paths agree on its ownership, but must still
be consumed before leaving its own outer arm. Closing one shared reader
does not release its slot while another remains live.

Only the chosen arm runs. For example, an `input` command in the other
arm does not execute or check invocation length. Runtime checks on the
chosen path still discard staged output on failure. There are no runtime
copies or runtime ownership joins: the checker verifies the two exits
and emits a shared continuation. If they cannot agree, it refuses to
emit any source.

The checker tracks origin slot, width and phase for each name; it rejects a
missing or consumed name, reuse, wrong phase, out-of-range index, fifth
live region or unclosed name. Its output buffer is never drained as stdout
after a compiler rejection, even if earlier lines were valid. The sole
successful exit emits a complete generated program. The diagnostic is
`buffer profile line N: reason` with exit status 2; line 0 denotes the
whole-file input-length check. `input` length mismatches in generated code
fail without draining staged output. A real OS write error is outside this
contract.

## Read-only helpers

Declare up to sixteen readers before the first program command. Indent
one `return byte INDEX`, `return min I J`, or `return max I J` by four
spaces. Each index must be smaller than the declared width. An
`inspect` call accepts a live writer or reader at least that wide; a
wider caller buffer exposes only its declared prefix.

```text
reader peak 4
    return max 0 2
input samples 4
inspect peak samples
set samples 2 90
inspect peak samples
freeze samples snapshot
inspect peak snapshot
close snapshot
```

The [example](borrow.buffer.insi) yields `CZZ` for input `ABCD`. The
first call reads a live writer without consuming it. The next operation
can write to that same owner, and the helper can also read a frozen
alias. Each reader compiles to a real separate function call, with one
borrowed handle and one scalar byte result. No buffer copies, heap,
additional runtime scratch or saved view are needed.

This is a synchronous, call-scoped read only. The helper grammar does
not allow writes, closes, allocation, nested calls, callbacks, or the
return of a view or handle. The checker rejects an incompatible call
or invalid helper, even if it is never invoked, without emitting source.
This guarantee does not extend to edits of the generated source, raw
InsiLang calls, or general user-defined functions.

## Run

From this directory with the [modular compiler](../../../compiler/seeds/README.md)
on PATH, Linux x64:

```sh
work=$(mktemp -d)
insic < checker.insi > "$work/checker" && chmod +x "$work/checker"
"$work/checker" < handoff.buffer.insi > "$work/body.insi" &&
    cat ../scoped.insi support.insi "$work/body.insi" | insic > "$work/demo" &&
    chmod +x "$work/demo"
printf 'ABCD' | "$work/demo"      # A!
```

It is important to check the build command's exit status. A failed native
compile or profile check must not leave an executable treated as current.
Only the generated source and runtime support are shipped with the
result, not the build-time checker. The generated program reserves four
additional handle slots (65268..65271) adjacent to the runtime library's
264 slots. All accesses are within that explicit partition. No heap or new
runtime coordinator, no claim of exact process RSS.

## Reproducible conformance

[Cases](cases.txt) are `mode|name|input|expect|instructions`; semicolons
in a case represent newlines. The maintained cases cover both outcomes of runtime decisions, common
continuations, rejection of asymmetric consumption and arm-local leaks,
arm-specific runtime input failures, handoffs, independent shared-reader lifetimes, last-reader close, active slot reuse,
write/read-after-consume, invalid size and syntax, and full-input refusal.
The commands below use only basic shell tools and the compiled artifact
above. An empty expected payload is a valid successful result.

```sh
set -eu
while IFS='|' read -r mode name input expected source; do
    case "$mode" in '#'*|'') continue ;; esac
    printf '%s\n' "$source" | tr ';' '\n' > "$work/program"
    rc=0
    "$work/checker" < "$work/program" > "$work/body.insi" 2>"$work/error" || rc=$?
    if [ "$mode" = reject ]; then
        test "$rc" = 2
        test ! -s "$work/body.insi"
        grep -q '^buffer profile line [0-9][0-9]*: ' "$work/error"
        continue
    fi
    test "$rc" = 0
    test ! -s "$work/error"
    cat ../scoped.insi support.insi "$work/body.insi" | insic > "$work/test"
    chmod +x "$work/test"
    rc=0
    printf '%s' "$input" | "$work/test" > "$work/out" 2>"$work/error" || rc=$?
    if [ "$mode" = runtime ]; then
        test "$rc" = 2
        test ! -s "$work/out"
        printf '%s\n' "$expected" | cmp - "$work/error"
    else
        test "$rc" = 0
        test ! -s "$work/error"
        printf '%s' "$expected" | cmp - "$work/out"
    fi
done < cases.txt
```

On Linux x64 and WASI, verification covered 379 successful executions,
321 build-time refusals and four runtime refusals per target, including
previous branching and capacity regressions. The reader-specific checks
use independent byte arrays and verify refusal of view returns, mutation
and short caller prefixes. Both targets returned identical generated
source and diagnostics and rebuilt deterministically. A differential
build confirmed that the demo retains three calls to one separate
reader body in both the native and Wasm binaries. The reader example
builds to 4,818 bytes on Linux and 4,471 on WASI without stripping.
No speed or RAM comparison was made.

**Scope:** this checks the structural rules of this restricted buffer
profile, provided its output/runtime are not edited. It does not check
unrestricted InsiLang, arbitrary lifetimes through general function calls,
arbitrary control flow or loops, FFI, raw `get` or `put`, threads, or OS
isolation. The model is not a replacement for a whole-language borrow checker.
