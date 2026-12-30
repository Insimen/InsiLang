# Compose one local InsiLang module and program

Use the existing verified [Linux x86-64 development launcher](README.md#unpack-and-try-it):

```sh
insi compose MODULE.insi PROGRAM.insi OUTPUT.insi
insi run OUTPUT.insi INPUT.txt RESULT.txt
```

`compose` is an explicit build step. It takes one local source module
and the program that uses it, in that order. It reads them once and
produces the module bytes, one inserted LF, then the program bytes.
The output is a normal source file for `insi run`. There is no search
path, import resolution, package manager, or dependency fetching.
Program functions can call earlier module functions under the ordinary
InsiLang rules.

Both input names must be regular leaf files in the working directory.
Directories, symbolic links, slashes and traversal are rejected.
The two inputs must be different files, including when one is a hard
link to the other. Both must start with a function after any leading
blank space. The assembled source can contain at most **4,092 bytes**,
including the inserted LF. Leave enough room for the separate data
records within the ordinary 4,096-byte `run` frame.

The launcher validates the combined source with the existing parser
before making the output visible. Duplicate function names, malformed
source, missing or forward function references, embedded source
dividers and the ordinary function and compiled-instruction caps
are still checked. No application function is invoked by this check.
Runtime arithmetic or data errors are only evaluated by a later
`run`. In either case, a failed build publishes no output file and
never replaces an existing name.

## Reproduce the two standard-library builds

From the repository root after [unpacking and checking the launcher](README.md#unpack-and-try-it):

```sh
(
    set -eu
    umask 077
    test -x ./insi
    work=$(mktemp -d ./.insi-compose-test.XXXXXXXX)
    trap 'rm -rf -- "$work"' 0
    cp -- stdlib/numeric.insi stdlib/ascii.insi stdlib/examples/scale.insi \
        stdlib/examples/reading.insi stdlib/examples/numeric.txt stdlib/examples/ascii.txt "$work/"
    cd "$work"

    ../insi compose numeric.insi scale.insi scale_program.insi
    ../insi compose ascii.insi reading.insi reading_program.insi
    ../insi run scale_program.insi numeric.txt numeric.out
    ../insi run reading_program.insi ascii.txt ascii.out
    printf '%s\n' 187 -188 1000 -1000 3 | cmp - numeric.out
    printf '%s\n' 'below zero' 'zero or above' -9223372036854775808 1 0 | cmp - ascii.out
    test "$(stat -c '%a' scale_program.insi)" = 600

    reject() {
        module=$1 program=$2 destination=$3 rc=0
        ../insi compose "$module" "$program" "$destination" > refusal.out 2> refusal.err || rc=$?
        test "$rc" -eq 2 && test ! -s refusal.out && test ! -e "$destination"
        cat refusal.err
    }

    printf '%s\n' 'fn min_int(x, y)' '    y' > collision.insi
    reject numeric.insi collision.insi duplicate.out
    ln -- numeric.insi alias.insi
    reject numeric.insi alias.insi repeated.out
    ln -s -- numeric.insi link.insi
    reject link.insi scale.insi linked.out
    printf '%s\n' 'fn source_with_separator(x)' '    x' '%%' > embedded.insi
    reject numeric.insi embedded.insi embedded.out
    reject ./numeric.insi scale.insi traversal.out

    cp -- scale_program.insi comparison.insi
    rc=0
    ../insi compose numeric.insi scale.insi scale_program.insi 2> existing.err || rc=$?
    test "$rc" -eq 2
    cmp -- comparison.insi scale_program.insi
    grep -F 'nothing was replaced' existing.err
)
```

## Isolation and scope

Composition reuses the launcher's regular-file checks, child resource
ceilings and two-second evaluator deadline. A separate sealed
10,179-byte validator is made from the exact pinned evaluator with
a change only at its validated closing-source boundary. It verifies
that the appended source divider ends the input, then exits instead
of dispatching any invocation. Its SHA-256 is
`a04f8541efd5176533d1d31d2adea1f713ad7a4e20f0bdfd15e9ae5764ecd49b`.
The ordinary and stream evaluator bytes and paths are unchanged.

Only the trusted launcher reads and publishes files. The validator
has only its stdio descriptors and an empty environment, under
`NoNewPrivs` and the same process ceilings. The result is written
into an unnamed temporary file, synced and linked atomically
without replacing any existing destination. Host file reads and
sync are outside the evaluator deadline. This does not grant
filesystem access to InsiLang guest code, implement imports,
or establish a general sandbox or portability beyond the tested
Linux x86-64 host.
