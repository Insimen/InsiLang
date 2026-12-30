# Configuration for small programs

Read settings once and look up text, integers, or flags by name. The
[index](settings.insi) stores offsets into the original input and returns strings as
byte views. The module does not allocate heap memory or integer vectors, and uses no
garbage collector.

```insi
fn main(n)
    let settings = config_read(n)
    let host = config_text(settings, "host", "localhost")
    let port = config_int(settings, "port", 8080)
    let end = write_bytes(0, host)
    write_lf(write_int(write_byte(end, 58), port))
```

## Try the service example

The [example](../../examples/config/service.insi) also reads a TLS flag
and checks the port range. It prints an endpoint without opening a
network connection. Use Bash at the repository root. Set `ic` to the
[verified Linux compiler](../../compiler/README.md#reproduce-the-compiler).
The same source works on the [portable targets](../../compiler/targets/README.md).

```sh
set -euo pipefail
work=$(mktemp -d)
cat stdlib/bytes.insi stdlib/native/{decimal,io}.insi stdlib/config/settings.insi > "$work/settings.insi"
cat "$work/settings.insi" examples/config/service.insi | "$ic" > "$work/service"
chmod 700 "$work/service"
"$work/service" < examples/config/service.conf
"$work/service" < /dev/null
printf 'host = local.test\r\nport = 9000' | "$work/service"
```

The three commands print the following lines.

```text
https://api.example.test:8443
http://localhost:8080
http://local.test:9000
```

## Settings format

Use one `name = value` pair per line. Blank lines and lines beginning
with `#` after leading whitespace are ignored. LF and CRLF are accepted,
and the last newline is optional. A key starts with an ASCII letter or
underscore. It can then include ASCII letters, digits, underscores,
hyphens and dots, up to 64 bytes total. Keys are case-sensitive.
Duplicate keys, malformed lines, bare CR, DEL and control bytes other
than TAB, LF and CRLF cause an error.

Spaces and tabs around the name and value are trimmed. Values can be
empty. Further equals signs and hash characters belong to the value.
Quotes, backslashes and dollar signs are literal. The parser never
expands variables or runs commands. Non-ASCII bytes in values are
preserved. Validate UTF-8 and escape content with the
[native writers](../native/README.md) when generating web output.

## Lookup API

| Function | Result |
| --- | --- |
| `config_read(n)` | Index the entire input using scratch slots 0–257. Return the index handle. |
| `config_has(index, key)` | Return 1 if present, including empty values. |
| `config_text(index, key, fallback)` | Return the trimmed byte view or the fallback for a missing key. |
| `config_int(index, key, fallback)` | Parse a [signed decimal integer](../native/decimal.md) or return the fallback for a missing key. |
| `config_bool(index, key, fallback)` | Accept lowercase `true` or `false` and return 1 or 0. Use 1 or 0 as the fallback. |
| `config_index(offset, count, base, capacity)` | Index one input range with an explicit starting scratch slot and key capacity. |

An index handle is a scratch slot number. Zero is a valid handle.
Use `config_has` to enforce required fields. Typed lookups fail if a
field is present but invalid, including an empty integer or flag.
The caller must keep each index's scratch slots separate from other
live data. Rebuilding an index in place replaces the previous one.
Previously returned text views still refer to the original input.

## Memory and work

`config_read(n)` is shorthand for `config_index(0, n, 0, 127)`. Set
capacity from 1 through 256. The index uses `4 + 2 × capacity` scalar
slots or **2,064 bytes** at the default. For four keys the index can
use **96 bytes**. This allocation is part of the runtime's existing
scratch space. Keep the index within its 65,536 slots. Extra space is
needed for the call stack and the ordinary input and output buffers.

The parser walks each input byte and hashes completed names. It probes
at most `capacity` buckets and compares the full name on collisions.
A full table can still answer queries. Inserting an extra key fails.
The index is intended for small configurations. Cache typed values in
locals when using them inside a hot loop.

## Checks and measurements

```sh
cat "$work/settings.insi" compiler/tests/config.insi | "$ic" > "$work/check"
cat "$work/settings.insi" compiler/tests/config-reuse.insi | "$ic" > "$work/reuse"
chmod 700 "$work/check" "$work/reuse"
"$work/check" < compiler/tests/config.txt
"$work/reuse" < examples/config/service.conf
wc -c "$work/service" "$work/reuse"
status=0
printf 'host=a\nhost=b\n' | "$work/service" > "$work/rejected" || status=$?
test "$status" = 2
test ! -s "$work/rejected"
```

The [checks](../../compiler/tests/config.insi) cover collisions, a full
table, scratch reuse, explicit input ranges, empty and missing values,
flags and both signed integer limits. Expect `Settings checks passed`.
The [reuse test](../../compiler/tests/config-reuse.insi) parses once
and reads the same decimal value 1,048,576 times. The sum is `8853127168`.

The portable Linux x86-64 compiler produced a 10,880-byte service command
and a 10,804-byte reuse test. The WebAssembly service module was
7,446 bytes. Both the Linux command and the WASI module in WasmEdge
processed a 65,536-byte input. On an AMD EPYC 9V74 Linux VM, five runs of
the native reuse test took 0.15–0.21 seconds each with GNU time. A single
sample of `/proc/PID/smaps_rollup` during that loop reported 28 KiB RSS.
This is a snapshot of the process on that host. Peak memory, virtual
reservations and timings depend on the runtime and workload.
