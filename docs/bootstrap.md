# Execution budgets and bootstrapping

The [modular compilers](../compiler/targets/README.md) share a frontend
and produce Linux, Windows, Android, macOS, iOS and WASI artifacts.
See the target matrix for where each artifact has run.

The [self-hosting Linux x86-64 compiler](../compiler/README.md) has
[its own language, memory layout and limits](../compiler/native.md).
The initial design below describes the earlier execution experiments.

## Initial limits

| Resource | Proposed hard limit |
| --- | ---: |
| UTF-8 source per compilation | 16 KiB |
| Local name / text literal | 48 / 256 bytes |
| Expression depth / local bindings | 32 / 32 |
| Instructions / operands | 2,048 / 96 |
| Vector length and each matrix dimension | 256 elements |
| Vector and matrix literal data per program | 4,096 elements, 16 KiB of data |
| Temporary numeric result storage per execution | 2,048 elements, 8 KiB of data |
| Execution budget | 8,192 work units |

These are proposed limits, not measurements of process memory. `matvec`
must not copy its matrix or input vector. The initial design uses a bounded
temporary area per execution, with allocations planned before each
operation. Check sizes, dimension products, offsets, and work totals for
overflow before accessing data. Literal data and temporary results have
separate limits. An error must not write outside the assigned slots or
return a partial result.

Charge one unit per instruction and one extra per dot-product element.
For `matvec`, reserve `r*c+r` extra units for the multiplications and one
output write per row. `at` costs only its instruction. Check the full cost
before an operation runs. The total budget covers the whole program and
does not reset on each call. Memory and instruction limits apply even
when some branches are skipped. Report violations with a diagnostic and
a source byte offset.

## Safety, performance, and portability

The initial programs cannot access files, networks, FFI, subprocesses, JIT,
or imports. Treat source as data that must be validated. Do not accept
external bytecode before defining and verifying its format. These limits
restrict the language program; they do not give the host an OS sandbox.

The early bootstrap runs on Linux x86-64. The
[piecewise compiler](../bootstrap/piecewise/README.md) has executed
the same function on Linux x86-64 and in a WebAssembly interpreter.
Windows x64, macOS ARM64 and ARM64 ELF objects were linked on Linux.
Those experiments are separate from the [current native compiler
checks](../compiler/targets/README.md) and [mobile tests](../compiler/device/README.md).
Use the same fixtures, expected results and diagnostic behavior, and
resource limits across platforms. Measure process startup, compilation,
execution, and peak RSS separately. Compare equivalent inputs, algorithms,
validation, rounding, hardware, and compiler settings. There are no
benchmarks yet that show a speed or memory advantage over another language.

## Rebuilding InsiLang

The [native compiler source](../compiler/insic.insi) builds itself using
a pinned compiler executable. Decode and verify the seed, compile the
source, then use each result to compile the same source again.
The [rebuild and test guide](../compiler/README.md) compares three
stages to the seed and shows how to change a diagnostic and reproduce
the modified compiler.

## Earlier bootstrap experiments

A compiler written in InsiLang cannot run itself without a working seed.
The [first Linux x86-64 starter](../bootstrap/README.md) runs a dot expression,
a bounded branch, a [fixed model on independent input records](../examples/support_queue/README.md),
and a [reusable InsiLang byte classifier](../bootstrap/lexer/README.md).
The classifier can group labels into spans. It is one lexer stage, not a
complete source lexer or compiler.
The separate [source evaluator](../bootstrap/evaluator/README.md)
runs earlier-only calls, bounded loops, immutable integer arrays and
byte input views, up to three consecutive scalar `let` bindings per function,
and signed guard comparisons. Its
[classifier](../bootstrap/evaluator/classify.insi) evaluates a bounded
weighted sum before choosing an integer label or a static text result.
A separate [fixed-point example](../bootstrap/evaluator/fixed_point.md)
uses checked integer division for deterministic scaling. A
[row-major example](../bootstrap/evaluator/dense_row.md) uses a scalar row
index in a third argument, without an extra array slot. A source is compiled once
per batch of up to 32 records, which share one execution budget. Results
are withheld until every record succeeds. Parse and invocation errors
report a line or record number without echoing the code or data. The [ASCII identifier tool](../bootstrap/evaluator/identifiers.insi)
reads a bounded byte view and returns its first separator offset. Neither
seed can run a general lexer or compiler. The larger
[source prototypes](../bootstrap/prototypes/README.md) still need nested
conditionals and richer results. A compiler additionally needs explicitly bounded output buffers.

The [frozen evaluator review](../bootstrap/evaluator/bootstrap-review.md)
records a previous ELF and the boundaries checked for that frozen commit.
This is artifact verification, not a source-to-binary rebuild. The
[Linux launcher](../bootstrap/launcher/README.md) runs a model and separate
local data with one command, including scalar, text, bounded matrix
vectors and cached two-layer functions. File handling stays in the
launcher; the exact embedded cache evaluator remains stdio-only.
Packed raw model input and raw binary output remain separate experiments.

These historical seeds remain separate from the current native compiler.
