# Build InsiLang with InsiLang

Start with the single-file Linux x86-64 compiler below. It builds the modular x64
compiler, which builds the other targets, including ARM64 sources with hexadecimal
literals. Use the [target build guide](targets/README.md) or choose the [seed for your
platform](seeds/README.md).

[`insic.insi`](insic.insi) reads InsiLang source and emits a complete
Linux x86-64 ELF executable. It implements the parser, type checks, name
resolution, machine code generation, branch and call patching, process
startup and ELF layout. The compiler is an ordinary program in the same
language as [these examples](../examples/selfhost/README.md). There is no
special path for compiling itself.

Start with [reproduction](#reproduce-the-compiler) to rebuild the compiler,
[compile a program](#compile-a-program) to run a quick example, or
[check the language and libraries](#check-the-language-and-libraries) to run
the verification samples.

## Reproduce the compiler

Run these commands in one Bash session at the repository root on **Linux
x86-64**. Use a directory where execution is allowed. GNU coreutils unpacks
and checks the seed. Only InsiLang compiles code. Keep the seed and each
output in separate files because redirection truncates an existing file.

```sh
set -euo pipefail
umask 077
test "$(uname -s)-$(uname -m)" = Linux-x86_64
work=$(mktemp -d "$PWD/.insic.XXXXXXXX")
(cd compiler && sha256sum --check SHA256SUMS)
tr a-f A-F < compiler/linux-x86_64.hex | basenc --base16 --decode > "$work/seed"
printf '%s  %s\n' ce74b0745f5f843db2248da903a1b177ffa046ba906dec0bde4491a42501eb18 "$work/seed" | sha256sum --check
chmod 700 "$work/seed"
"$work/seed" < compiler/insic.insi > "$work/stage1"
cmp "$work/seed" "$work/stage1"
chmod 700 "$work/stage1"
"$work/stage1" < compiler/insic.insi > "$work/stage2"
cmp "$work/stage1" "$work/stage2"
chmod 700 "$work/stage2"
"$work/stage2" < compiler/insic.insi > "$work/insic"
cmp "$work/stage2" "$work/insic"
chmod 700 "$work/insic"
sha256sum "$work/seed" "$work/stage1" "$work/stage2" "$work/insic"
```

All four files are 25,331 bytes and have the same SHA-256 digest. Keep
`$work/insic` as the compiler for subsequent builds. The only operating
system dependency for compiling or running a native program is the Linux
kernel on x86-64. There is no assembler, external linker, interpreter,
libc, package manager or other language toolchain in the build path.

## Compile a program

```insi
fn main(n)
    write_lf(write_bytes(0, "Hello, InsiLang!"))
```

Combine the modules you use and exactly one program with `main`. End each
source file with a newline. All declarations share one namespace. Each
module you include takes space in the executable.

```sh
cat stdlib/native/io.insi examples/selfhost/hello.insi | "$work/insic" > "$work/hello"
cat stdlib/native/io.insi examples/selfhost/sum.insi | "$work/insic" > "$work/sum"
chmod 700 "$work/hello" "$work/sum"
"$work/hello" < /dev/null
"$work/sum" < examples/selfhost/numbers.txt
"$work/sum" < examples/selfhost/negative.txt
"$work/sum" < examples/selfhost/minimum.txt
```

Expect `Hello, InsiLang!`, `42`, `-9` and `-9223372036854775808`, each on
its own line. Programs read stdin to EOF before calling `main(n)` with
the input byte count. Return the number of bytes to publish on stdout.
An empty file such as `/dev/null` gives `n == 0`. Shell redirection can
create an empty output file even when compilation fails. Check the status
before running an output.

## Check the language and libraries

```sh
"$work/insic" < compiler/tests/language.insi > "$work/language"
cat stdlib/*.insi stdlib/native/*.insi compiler/tests/library.insi | "$work/insic" > "$work/library"
chmod 700 "$work/language" "$work/library"
"$work/language" < /dev/null > "$work/language.out"
printf 'OK\n' | cmp - "$work/language.out"
"$work/library" < examples/json_exchange/request_normal.json > "$work/library.out"
printf 'Library checks passed = 50\n' | cmp - "$work/library.out"
```

[Language checks](tests/language.insi) exercise mutual recursion, checked
arithmetic, precedence, signed comparisons, an eight-argument call, the
last scratch slot, a 256-element vector, folds and branch-local names.
[Library checks](tests/library.insi) exercise the modules in one executable.
The JSON fixture must contain exactly the supplied bytes.

Check [Unicode boundaries](tests/utf8.insi) and compare the
[web example](../examples/selfhost/web.insi) byte for byte. An overlong
UTF-8 sequence must be rejected before any output is published.

```sh
cat stdlib/native/io.insi stdlib/native/utf8.insi compiler/tests/utf8.insi | "$work/insic" > "$work/utf8"
cat stdlib/native/*.insi examples/selfhost/web.insi | "$work/insic" > "$work/web"
chmod 700 "$work/utf8" "$work/web"
printf '%s' 'A😁é€' | "$work/utf8" > "$work/utf8.out"
printf '5\n' | cmp - "$work/utf8.out"
printf '%s' 'Coffee & <café> "A"' | "$work/web" | cmp - examples/selfhost/web.txt
status=0
printf '\300\200' | "$work/web" > "$work/bad" 2> "$work/message" || status=$?
test "$status" = 2
test ! -s "$work/bad"
printf 'Invalid UTF-8.\n' | cmp - "$work/message"
```

An unresolved call in either arm of a branch must fail at compile time.
An arithmetic overflow after a buffered write must fail at run time.
Both must return status 2 with an empty stdout.

```sh
status=0
"$work/insic" < compiler/tests/reject.insi > "$work/rejected" 2> "$work/diagnostic" || status=$?
test "$status" = 2
test ! -s "$work/rejected"
printf 'Insi E6 at byte 52: unknown name\n' | cmp - "$work/diagnostic"
"$work/insic" < compiler/tests/overflow.insi > "$work/overflow"
chmod 700 "$work/overflow"
status=0
"$work/overflow" < examples/selfhost/numbers.txt > "$work/result" || status=$?
test "$status" = 2
test ! -s "$work/result"
```

## Check the address space limit

On the Linux x86-64 test host, the compiler also rebuilt under a 4 MiB
virtual address space limit. To repeat the test in Bash, set the limit
inside a subshell. This measures whether the build fits this cap on a
given system. It does not measure peak resident memory or speed.

```sh
(ulimit -v 4096 && exec "$work/insic") < compiler/insic.insi > "$work/limited"
cmp "$work/insic" "$work/limited"
```

## Change the compiler

Copy `compiler/insic.insi` to `$work/edit.insi`. Change the string
`"unknown name"` to `"unbound name"` in the copy. Rebuild it twice.

```sh
"$work/insic" < "$work/edit.insi" > "$work/changed"
chmod 700 "$work/changed"
"$work/changed" < "$work/edit.insi" > "$work/changed-again"
cmp "$work/changed" "$work/changed-again"
status=0
"$work/changed" < compiler/tests/reject.insi > "$work/rejected" 2> "$work/diagnostic" || status=$?
test "$status" = 2
test ! -s "$work/rejected"
printf 'Insi E6 at byte 52: unbound name\n' | cmp - "$work/diagnostic"
"$work/changed" < compiler/insic.insi > "$work/restored"
cmp "$work/insic" "$work/restored"
```

For code generator changes, keep building until consecutive stages match
and retest programs compiled by the new stage. Introduce new syntax by
first implementing it using the previous compiler's language. Use that
intermediate compiler to build source that uses the new feature.

## Seed and trust

The first bootstrap used a small manually encoded native machine-code
translator for a restricted scalar subset. Successive InsiLang builds
added language features and replaced that translator. This repository
ships the current [compiler as hexadecimal bytes](linux-x86_64.hex) and
its complete corresponding source. The older experimental evaluators in
`bootstrap/` are independent. The temporary first translator is outside
this reproducible chain.

The seed is executable code. Start with a trusted checkout. The hashes
check integrity and the comparisons establish a reproducible fixed point
from that seed. They cannot independently establish seed provenance or
prove compiler correctness. Review [the native format and
limits](native.md) before using it. Run only trusted binaries.
