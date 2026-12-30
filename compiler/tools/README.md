# Remove unused functions before a release build

Run [trim.insi](trim.insi) before compiling a portable command or handler if you want
to omit unused functions. It follows static calls from `main`, including recursion and
forward calls, and keeps retained functions in source order. It handles line comments,
quoted literals, and hash collisions. The build adds no loader, function table, or
runtime memory cost.

Run in Bash from the repository root with a [verified Linux compiler](../seeds/README.md)
at `$ic`. Check the complete program first so that compiler errors in
unused functions still surface.

```sh
set -euo pipefail
work=$(mktemp -d)
cat stdlib/native/io.insi compiler/tools/trim.insi | "$ic" > "$work/trim"
chmod 700 "$work/trim"
cat stdlib/bytes.insi stdlib/native/{decimal,io}.insi stdlib/config/settings.insi \
    examples/config/service.insi > "$work/app.insi"
"$ic" < "$work/app.insi" > "$work/full"
"$work/trim" < "$work/app.insi" > "$work/small.insi"
"$ic" < "$work/small.insi" > "$work/small"
chmod 700 "$work/full" "$work/small"
"$work/small" < examples/config/service.conf
"$work/full" < examples/config/service.conf | cmp - <("$work/small" < examples/config/service.conf)
wc -c "$work/full" "$work/small"
```

With the portable Linux x64 seed the tool uses 6,170 bytes on disk.
The service drops from 9,914 to 7,594 bytes. The [HTTP API](../../examples/web/README.md)
drops from 19,745 to 18,672 bytes before linking the socket adapter.
For a local HTTP service, run this step on the concatenated application
source, compile it, then run the [listener linker](../web/linux.insi).

Use complete [portable programs](../native.md) up to 65,536 bytes with
at most 256 declarations. Use a column-zero `fn` followed by a space,
with calls and opening parentheses on the same line. The tool relies
on the compiler to check syntax and types. Keep the unmodified sources
for programs with externally invoked functions or positional linker
stubs, including the GPU adapters. This pass removes entire unreachable
functions. It preserves expressions inside reachable functions.

## Pack source modules

[pack.insi](pack.insi) removes blank and comment-only lines from each
source module, preserving indentation, quoted text and trailing comments.
It adds a final LF if the last retained line has no terminator. Run the
packer on each input separately and concatenate the output in declaration
order. Every input and the concatenated result must each fit the portable
65,536-byte limit. Line numbers in diagnostics refer to the packed source.

The [Windows server build](../server/windows.md) uses this step to fit
the compiler source into 60,661 bytes. Packing preserves every declaration
and requires no support in the resulting executable. Use a current
modular compiler to build the packer.

For explicit module names, direct imports and private functions, use the
[bounded namespace resolver](../modules/README.md) on the bundled sources
before compiling or trimming. No module tables ship in the generated app.
