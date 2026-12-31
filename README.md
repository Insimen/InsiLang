# InsiLang

![InsiLang’s glass-layer illustration](docs/assets/insi-lang-hero.webp)

InsiLang is a programming language from Insimen for programs that need
clear numerical code and explicit resource limits. Blocks use indentation,
not braces or semicolons. Include the library modules you use, then compile
to native code or WebAssembly.

This is the public source repository. Development history before the initial
public snapshot is kept separately; earlier measurements refer to that
history. Current checks run here.

[Get started](docs/getting-started.md) · [Language guide](compiler/native.md#modular-language) · [Examples](examples/README.md) · [Standard library](stdlib/README.md)

## Run your first program

The [Hello example](examples/selfhost/hello.insi) prints one line:

```insi
fn main(n)
    let s = "Hello, InsiLang!"
    let end = write_bytes(0, s)
    write_lf(end)
```

Run this from a trusted checkout on **Linux x86-64**, with Bash and GNU
coreutils. It checks the included compiler seed, then builds and runs
the example in a temporary directory. It installs nothing.

```bash
(
    set -euo pipefail
    umask 077
    test "$(uname -s)-$(uname -m)" = Linux-x86_64
    work=$(mktemp -d)
    trap 'rm -rf -- "$work"' EXIT
    seed=insic-linux-x64
    tr a-f A-F < "compiler/seeds/$seed.hex" | basenc --base16 --decode > "$work/$seed"
    grep "  $seed\$" compiler/seeds/SHA256SUMS | (cd "$work" && sha256sum --check --status)
    chmod 700 "$work/$seed"
    cat stdlib/native/io.insi examples/selfhost/hello.insi | "$work/$seed" > "$work/hello"
    chmod 700 "$work/hello"
    "$work/hello" </dev/null
)
```

Expected output: `Hello, InsiLang!`

On another host, choose a [platform seed](compiler/seeds/README.md).
For several source files, see the [module build](compiler/modules/README.md#build-in-one-command).
The Linux x64 host builds Linux x64, Linux ARM64, Windows x64, WASI and
macOS ARM64 objects. Cross-output checks are separate from native execution
and linking. Use the [verified formatter](tools/format/README.md)
to check or format complete portable programs without editing the input.

## What you can build

| I want to build… | Start here |
| --- | --- |
| A command-line tool or data report | [Sales report from JSON](examples/general/README.md), [Offline order summary](tools/order-summary/README.md), [CSV to JSON](tools/csv-report/README.md), [Keyword ranking](tools/keyword-rank/README.md), [collections](stdlib/collections/README.md), [JSON](stdlib/json/README.md), [configuration](stdlib/config/README.md) |
| A website or API | [HTTP API](examples/web/README.md), [server-rendered handbook](examples/web/pages/README.md), [HTTPS document service](examples/service/README.md) |
| A site with rounded icons | [Optional SVG catalog](stdlib/icons/README.md): 4,304 names in eight styles. Include only the SVGs you use. |
| A numerical or AI workload | [Small CPU models](examples/ai/README.md), [scientific functions](stdlib/math/scientific.md), [decimal arithmetic](stdlib/math/precision.md), [Transformer training and checkpoints](stdlib/llm/README.md) |
| A native host integration | [Apple Silicon score preview](examples/macos-score-preview/README.md), a source example that links an InsiLang object |

For persistent data, see [transactional storage](stdlib/db/README.md).
The [browser components](examples/browser/README.md) fetch and inspect
HTML; they do not render it or run JavaScript. The examples are not
deployed services or distributed apps. The [GPU paths](stdlib/llm/gpu-training.md)
remain experimental; their guides say what ran and what still needs testing.

## Platform coverage

The [compiler frontend](compiler/core.insi) and code generators are
InsiLang source. Follow the [rebuild guide](compiler/README.md) and
[compiler target checks](compiler/targets/README.md) to reproduce them.
The table describes the scope of the linked checks, some from earlier
revisions. It does not imply identical runtime features on every target.

| Target | What has been checked |
| --- | --- |
| Linux x86-64 | Native compiler builds and conformance. |
| [Linux ARM64](compiler/targets/arm64.md) | Native command and shared-library rebuilds. |
| [Windows x64](compiler/targets/windows.md) | Native command-line checks on Windows Server. |
| [macOS Apple Silicon](compiler/targets/apple.md) | Native Apple Silicon checks. Target objects use the system linker. |
| [WebAssembly](compiler/targets/wasm.md) | WASI Preview 1 command rebuilt under WasmEdge. |
| [Android and iOS](compiler/device/README.md) | ARM64 command/library or linkable device objects. Physical-device execution remains unverified. |

[Native workflow](.github/workflows/native.yml) · Earlier host run (historical CI run 52005739983) · [Service workflow](.github/workflows/service.yml)

## Limits and measurements

The portable compiler reads up to **65,536 bytes** of source and emits
up to **1 MiB**. For larger inputs, choose an opt-in [server compiler profile](compiler/server/README.md).
The [performance notes](compiler/performance.md) and [benchmarks](compiler/benchmarks/README.md)
record the machine, workload, and baseline. Executable size is not RAM use.

Want to try one expression without compiling a program? The separate
[expression starter](bootstrap/README.md) evaluates `dot([1, 2], [3, 4])`
and prints `11`.

## Contribute

Contributions to the compiler, libraries, examples, tests and documentation
are welcome. Read the [contribution guide](CONTRIBUTING.md) before opening
a pull request. Report security concerns through the [security policy](SECURITY.md).

[Report an issue](https://github.com/Insimen/InsiLang/issues)

## License

Founded and created by Samuel Berrit Olam. Copyright © 2026 PT Implementasi
Sistem Manajemen (Insimen).

InsiLang's original code and documentation are available under either the
[MIT License](LICENSE-MIT) or the [Apache License 2.0](LICENSE), at your option
(`MIT OR Apache-2.0`).

Third-party material retains its own license. The Material Symbols Rounded
artwork and its adaptations, including the SVG embedded in the web icon example,
remain subject to Apache 2.0. See [NOTICE](NOTICE) and the
[icon asset notices](stdlib/icons/licenses/NOTICE.txt) for attribution.
