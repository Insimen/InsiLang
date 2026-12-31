# Get started with InsiLang

Start from a trusted checkout. The compiler reads one source unit from
standard input and writes a binary to standard output. A source unit
contains the library modules you need followed by a program with
`main(n)`. The parameter `n` holds the number of input bytes. Return the
number of output bytes to publish.

```insi
fn main(n)
    write_lf(write_bytes(0, "Hello, InsiLang!"))
```

To verify the compiler before using it, run `bash tools/release/check.sh` on
a Linux x86-64 or ARM64 host from the repository root. See the [one-command
verification guide](../tools/release/README.md) for actual execution coverage,
WASI checks and optional local bundles. This does not create a public release.

## Compile on Linux

Use Bash at the repository root on Linux x86-64. On ARM64 change the
`seed` line to `seed=insic-arm64`. Use the same architecture as the host.
The [manifest](../compiler/seeds/SHA256SUMS) covers the decoded file.

```sh
set -euo pipefail
seed=insic-linux-x64
work=$(mktemp -d)
tr a-f A-F < "compiler/seeds/$seed.hex" | basenc --base16 --decode > "$work/$seed"
grep -F "  $seed" compiler/seeds/SHA256SUMS | (cd "$work" && sha256sum --check)
chmod 700 "$work/$seed"
cat stdlib/native/io.insi examples/selfhost/hello.insi | "$work/$seed" > "$work/hello"
chmod 700 "$work/hello"
"$work/hello" < /dev/null
```

Expect `Hello, InsiLang!` followed by a line feed. Continue with
the [sales report](../examples/general/README.md), [language guide](../compiler/native.md#modular-language),
[standard library](../stdlib/README.md), [AI examples](../examples/ai/README.md)
or [rebuilding the compiler](../compiler/targets/README.md).
For several source files, the [local module/package build](../compiler/modules/README.md#build-in-one-command)
on Linux x86-64 supports `linux-x64`, `linux-arm64`, `windows-x64`,
`macos-arm64-object` and `wasi`. Cross-compilation produces target files;
macOS objects require separate system linking, and target execution must
be verified on the appropriate host or runtime.

## Other platforms

- [Windows x64](../compiler/targets/windows.md) runs the decoded PE file directly.
- [Apple Silicon](../compiler/targets/apple.md#reproduce-the-compiler-objects)
  uses the system linker to turn each Mach-O object into a command.
- [Android and iOS](../compiler/device/README.md) have a physical device
  kit. The iOS test needs a development signature and paired device.
- [WebAssembly](../compiler/targets/wasm.md) runs under WASI Preview 1.

## Earlier expression starter

The separate expression starter accepts a single expression directly.

```insi
dot([1, 2], [3, 4])
```

`dot` multiplies each pair and adds the results: `1 × 3 + 2 × 4 = 11`.
Change the last number to 5 and the expected result becomes 13.
[View the one-line source](../examples/first_steps.insi).

### Give a result a name

```insi
let score = dot([1, 2], [3, 4])

if score > 10
    "pass"
else
    "try again"
```

`let` names the result. Put `if` and `else` on separate lines and indent each
result with four spaces. Align `else` with `if`. There's no punctuation at the
end of a line to remember. The expected result is `"pass"`.
[View the branch example](../examples/branch_score.insi).

The [Linux x86-64 starter](../bootstrap/README.md) ran the one-line example
and this branch program. Try a comparison that selects the other arm in
[the changed-input example](../examples/branch_score_fallback.insi).
That one prints `"try again"`. Other syntax remains proposed unless marked
as run. Next, [try the standard library](../stdlib/README.md) or
[compile a five-line function for web and native targets](../bootstrap/piecewise/README.md).
