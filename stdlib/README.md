# InsiLang standard library

Choose modules by task and include only what the program uses. The tables
below give the source order and point to examples and memory limits.

[Application modules](#application-modules) · [Source order](#numerical-and-application-source-order) · [Core and native modules](#core-and-native-modules) · [Verification examples](#run-and-verify-the-applications)

## Application modules

| Module | Use |
| --- | --- |
| [JSON](json/README.md) | Validate UTF-8, navigate nested objects and arrays, read exact integers |
| [CSV](native/csv.md) | Bounded record parsing, quoted fields and deterministic escaping |
| [Threshold summaries](analytics/README.md) | Exact ranged byte and signed32 threshold counts and sums |
| [Stable top-k ranking](analytics/topk.md) | Rank bounded signed64 score ranges with stable source-index ties |
| [Exact integer quantiles](analytics/quantile.md) | Select lower or upper discrete rank and median without rearranging readings |
| [Weighted discrete quantiles](analytics/weighted-quantile.md) | Exact weighted median and quantile values without expanding readings |
| [Streaming integer statistics](analytics/stream-stats.md) | Mergeable signed16 count, sum, extrema and exact variance |
| [Editor protocol framing](editor/README.md) | Bounded LSP framing and UTF-16 position mapping; no transport or language server |
| [Collections](collections/README.md) | Integer maps, ordered sets, ring queues and priority queues |
| [Named records](../compiler/records/README.md) | Generate checked record fields at build time |
| [Form fields](web/form.md) | Bounded identifier, UTF-8 text and signed integer validation |
| [HTTP](web/README.md) and [REST](web/rest.md) | Framing, routes, typed keys, conditional writes, bearer credentials |
| [WebSocket framing](web/websocket.md) | Bounded frame and fragmented UTF-8 validation; no transport or handshake |
| [Rounded icons](icons/README.md) | Render bounded local SVG references from a native web app; pick only the individual assets you use |
| [Database](db/README.md) | Indexed snapshots, transactions, file catalogs and compaction |
| [Parallel computation](compute/README.md) | Range jobs, exact integer aggregates and bounded file processing |
| [Named file capabilities](server/capability_file.md) | Read bounded, explicitly inherited regular-file descriptors on Linux x86-64 server; no path opening |
| [CLI file-label identity](cli/file_labels.md) | Resolve a bounded exact argument label to a trusted application slot on Linux x86-64 and WASI; no filesystem authority |
| [Worker channels](compute/channel.md) and [fan-in](compute/fanin.md) | Bounded signed-word messages, per-producer FIFO and cancellation on Linux x86-64 server |
| [Browser components](../examples/browser/README.md) | HTTPS URLs, response framing, HTML trees, selectors and navigation |
| [Semantic versions](package/README.md) | Validate, inspect, order and match bounded package versions offline |
| [Dependency change impact](package/impact.md) | Fixed-graph conservative transitive dependent mask |
| [Configuration](config/README.md) | Typed settings backed by input views |

The [sales report](../examples/general/README.md) combines JSON, named
records, a map and a priority queue. The [document service](../examples/service/README.md) combines modules
with a native TLS integration. Each guide lists its source order and
reserved memory. Choose only the modules used by a program.

## Numerical and application source order

The [modular compiler](../compiler/targets/README.md) can combine 26
portable core and numerical modules. The first six rows require a [server compiler](../compiler/server/README.md).
On Windows x64 and ARM64 CPU builds, insert `llm/serial.insi` immediately
before `llm/parallel.insi` and use one worker. Use only the rows needed
by your program, then append a single `main`.

| Task | Source files in dependency order |
| --- | --- |
| [Causal Transformer training and generation](llm/README.md) | `native/io.insi`, `native/binary.insi`, `llm/parallel.insi`, `llm/transformer.insi`, `llm/backward.insi`, `llm/checkpoint.insi` |
| [Llama inference](llm/llama.md) | `native/io.insi`, `native/binary.insi`, `math/decay.insi`, `math/scientific.insi`, `llm/parallel.insi`, `llm/llama.insi` |
| [GPU training](llm/gpu-training.md) | `native/io.insi`, `native/binary.insi`, `../compiler/gpu/tiles.insi`, `../compiler/gpu/matvec.insi`, `llm/transformer.insi`, `llm/gpu-training.insi`, `llm/checkpoint.insi`. Follow the platform guide for linking and the Windows prefix. |
| [Distributed gradient factors](llm/factors.md) | GPU training sources, `llm/replica.insi`, `llm/factors.insi` |
| [Distributed checkpoint averaging](llm/distributed.md) | CPU or GPU training sources, `llm/replica.insi`, `llm/distributed.insi`, then `llm/distributed-cpu.insi` or `llm/distributed-gpu.insi` |
| [Resident CUDA training](../compiler/gpu/cuda/README.md) | `../compiler/gpu/cuda/stub.insi`, `native/{io,binary}.insi`, `llm/{transformer,resident,checkpoint,replica}.insi`, `../compiler/gpu/cuda/driver.insi`. Link the generated module after compiling. |
| [Service settings](config/README.md) | `bytes.insi`, `native/{decimal,io}.insi`, `config/settings.insi` |
| [Text matching, search and bounded integers](web/README.md#reusable-byte-operations) | `web/views.insi` |
| [HTTP applications](web/README.md) | `native/io.insi`, `web/{views,request,response}.insi`, optional `native/{utf8,web}.insi` and `web/query.insi`, your route and `web/app.insi` (provides main) |
| [INT8 matrices and neural layers](ai/README.md) | `ai/tensor.insi` |
| [Softmax and causal attention](ai/README.md#softmax-and-attention) | `math/decay.insi`, `ai/tensor.insi`, `ai/attention.insi` |
| [Online perceptron training](ai/learning.md) | `ai/learning.insi` |
| [Fixed-point scientific functions](math/scientific.md) | `math/decay.insi`, `math/scientific.insi` |
| [Decimal roots and division](math/precision.md) | `native/io.insi`, `math/precision.insi` |
| [Checked signed ratios and rounding](math/ratio.md) | `math/ratio.insi` |

The [AI examples](../examples/ai/README.md) use `native/io.insi` to print
their results. The older single-file compiler can bootstrap the modular
compiler. Use the modular build for `dot8` and the [checked byte
operations](../compiler/native.md#modular-language) `find8`, `span8`,
`same8`, `copy8` and `sum8`.

## Core and native modules

The [self-hosting compiler](../compiler/README.md) can build all 11
modules here together with the nine [native modules](native/README.md)
for buffered output, [decimal input](native/decimal.md),
[calendar dates](native/calendar.md), [file names and extensions](native/path.md),
[Unicode text](native/utf8_text.md), [binary integers](native/binary.md),
[Base64](native/base64.md), [UTF-8](native/utf8.md) and
[HTML, JSON and URL writing](native/web.md). Use
[the native examples](../examples/selfhost/README.md) to compile selected
modules, or [run the combined checks](../compiler/README.md#check-the-language-and-libraries).
Only include modules you need to minimize executable size. All source
files share a namespace. Define view-returning functions before use.

The limits in the launcher examples apply to that launcher. The
[portable modular compiler](../compiler/native.md) supports vectors of up
to 256 elements and scalar folds over up to 65,536 indices. Individual
library functions can impose smaller limits. The original single-file
compiler limits both forms to 256. The native UTF-8, Base64 and web writers handle
the full 65,536-byte input in chunks.

## Modules shared with the launcher

These pure InsiLang modules cover [integers](#checked-numbers),
[fixed-point arithmetic](#fixed-point-arithmetic), [arrays](#integer-arrays),
[statistics](#scaled-statistics), [bytes](#ascii-and-byte-views),
[ASCII text and hexadecimal conversion](text.md),
[URL components](#url-query-components) and two small JSON formats.
They have no host dependencies. Use the functions listed in the tables
as entry points. Other declarations in those modules are implementation helpers.

With the [stock Linux x86-64 launcher](../bootstrap/launcher/README.md),
select a single module with [`insi compose`](../bootstrap/launcher/compose.md).
The numeric, fixed, vector, stats, ASCII, bytes, text and codec modules
each have seven declarations, leaving one of the eight function slots
for an application. You can also call a module directly with `insi run`.

## Checked numbers

[Numeric source](numeric.insi) uses signed 64-bit integers throughout.

| Function | Contract |
| --- | --- |
| `min_int(a, b)` / `max_int(a, b)` | Return the smaller or larger input. |
| `clamp_int(value, lower, upper)` | Clamp to inclusive bounds. Reject reversed bounds. |
| `floor_div(value, divisor)` | Return the quotient rounded toward negative infinity. Require a positive divisor. |
| `floor_mod(value, divisor)` | Return the corresponding remainder from `0` through `divisor - 1`. Require a positive divisor. |

For example, `floor_div(-17, 5)` gives **−4** and
`floor_mod(-17, 5)` gives **3**. The remainder helper uses the
truncating quotient to avoid an overflowing floor-quotient product
at the signed minimum. The evaluator's normal checked arithmetic
remains in force for application code too.

## Fixed-point arithmetic

[Fixed-point source](fixed.insi) keeps decimal quantities in signed
integer units. At scale 100, `125` represents 1.25. Scales and divisors
must be positive. Each operation rounds once to the nearest integer,
with exact ties **away from zero**.

| Function | Result |
| --- | --- |
| `round_div(value, divisor)` | Round `value / divisor`. Both `5 / 2` and `-5 / 2` round away from zero to 3 and −3 respectively. |
| `fixed_mul(left, right, scale)` | Round `left × right / scale`. At scale 100, `125 × 150` gives 188. |
| `fixed_div(value, divisor, scale)` | Round `value × scale / divisor`. At scale 100, `100 / 300` gives 33. |
| `rescale(value, from_scale, to_scale)` | Round `value × to_scale / from_scale`, converting between units. |
| `basis_points(amount, rate)` | Return the rounded adjustment `amount × rate / 10000`. A rate of 75 means 0.75%. |

The [rate example](examples/apply_rate.insi) adds the **rounded adjustment**
to the original amount. For `apply_rate(1250, -500)` the adjustment is
−62.5, rounded to −63, so the result is **1187**.

Rounding compares the signed remainder to half the divisor rounded up.
The product helper splits each operand into whole units and a remainder
before multiplying. This lets `basis_points(-9223372036854775808, 10000)`
return the signed minimum unchanged. Every intermediate must still fit
in a signed 64-bit integer. With very large divisors the product of two
remainders can exceed that limit even if the final answer would fit.

## Integer arrays

[Vector source](vector.insi) takes nonempty `[int]` views. Each operation
scans its input once and carries a single integer accumulator. It uses
checked signed 64-bit arithmetic and does not copy or sort the arrays.

| Function | Contract |
| --- | --- |
| `sum_int(values)` | Sum the lanes from left to right. |
| `min_array(values)` / `max_array(values)` | Return the smallest or largest lane, including on a one-element input. |
| `dot_int(left, right)` | Check equal lengths before multiplying corresponding lanes and adding the products. |

For example, `dot_int([1,2], [3,4])` returns **11**. The
[mean example](examples/mean.insi) divides the sum by the length.
`mean_int([-8,2,1])` returns **−1** because division truncates toward zero.

## Scaled statistics

[Statistics source](stats.insi) takes nonempty integer arrays. The
`scale` argument must be positive. The scaled functions multiply the
exact statistic by this scale, then **truncate toward zero**. A scale
of 100 keeps two decimal places. No floating-point conversion or
temporary array is needed.

| Function | Result for an array of length `n` |
| --- | --- |
| `sum_squares(values)` | Sum of each lane squared. |
| `mean_scaled(values, scale)` | Arithmetic mean in the requested units. |
| `variance_numerator(values)` | Exact integer `V = n × sum_squares(values) − sum(values)²`. |
| `population_variance(values, scale)` | Scaled `V / n²`. A single value gives zero. |
| `sample_variance(values, scale)` | Scaled `V / (n × (n − 1))`. Requires at least two values. |

For `[1,2,4]`, the sum of squares is 21 and `V` is 14. At scale 100
the population variance gives **155** and the sample variance gives
**233**. Neither calculation rounds the mean first. The
[sample band example](examples/sample_band.insi) compares `V` directly
with `4 × n²` to detect population variance above 4. It classifies
`[0,4,5]` as `variable` even though the integer part of the variance is 4.

### Run the fixed-point and statistics examples

[Verify and unpack the launcher](../bootstrap/launcher/README.md#unpack-and-try-it)
on Linux x86-64. From the repository root, use a new directory.

```sh
mkdir numbers-demo
cp stdlib/fixed.insi stdlib/stats.insi stdlib/examples/apply_rate.insi stdlib/examples/sample_band.insi numbers-demo/
cp stdlib/examples/fixed.txt stdlib/examples/stats.txt numbers-demo/
cd numbers-demo
../insi compose fixed.insi apply_rate.insi rate.insi
../insi compose stats.insi sample_band.insi band.insi
../insi run rate.insi fixed.txt fixed.out
../insi run band.insi stats.txt stats.out
paste fixed.txt fixed.out
paste stats.txt stats.out
```

The following results correspond to the records in order, one per line.

| Records | Expected results |
| --- | --- |
| [fixed.txt](examples/fixed.txt) | `3`, `-3`, `-1`, `-9223372036854775808`, `1`, `188`, `-188`, `33`, `-1235`, `150`, `-9223372036854775808`, `1187` |
| [stats.txt](examples/stats.txt) | `25`, `-166`, `9223372036854775807`, `14`, `155`, `233`, `0`, `16777216`, `33554432`, `steady`, `variable` |

For each failure check below, use the first valid record from the
corresponding example followed by the invalid record in a separate
two-line input. Run the same program with a new output name. The stock
launcher reports invocation record 2, exits with status 2 and creates no file.

| Program | Invalid record | Reason |
| --- | --- | --- |
| `rate.insi` | `round_div(1, 0)` | Zero divisor. |
| `rate.insi` | `fixed_mul(1, 2, -1)` | Negative scale. |
| `rate.insi` | `basis_points(9223372036854775807, 10001)` | Result overflows. |
| `rate.insi` | `fixed_mul(4000000000, 4000000000, 5000000000)` | Intermediate product overflows. |
| `band.insi` | `sample_variance([3], 1)` | Only one observation. |
| `band.insi` | `population_variance([1], 0)` | Zero scale. |
| `band.insi` | `mean_scaled([2], 9223372036854775807)` | Scaled result overflows. |

## ASCII and byte views

[ASCII source](ascii.insi) supports decimal input and byte prefixes.
See the [text and hexadecimal guide](text.md) for case conversion,
trimming and the byte codec.

| Function | Contract |
| --- | --- |
| `ascii_digit(byte)` | Translate one ASCII byte from `0` through `9` into its numeric value; reject all other byte values. |
| `parse_ascii_int(source)` | Parse one or more ASCII digits with an optional leading minus. The whole input must match. Reject out-of-range values instead of wrapping. |
| `bytes_starts_with(source, prefix)` | Return 1 on a matching byte prefix and 0 otherwise. An empty prefix matches. No Unicode or case folding is done. |

The number parser accepts leading zeros and the full signed 64-bit
range, including `-9223372036854775808`. Empty input, a lone minus,
whitespace, leading plus, separators and non-ASCII digits are errors.
The byte-prefix function accepts any byte, including NUL and bytes
above 127. Use `hex"..."` for those bytes in data records. These
helpers do not create strings, slice views or decode Unicode.

[Raw byte operations](bytes.insi) compare byte values exactly and work
on empty views. Search and count require a target from 0 through 255,
even when the input is empty.

| Function | Contract |
| --- | --- |
| `bytes_equal(source, other)` | Return 1 for the same length and content, otherwise 0. |
| `bytes_ends_with(source, suffix)` | Return 1 for a matching suffix, otherwise 0. The empty suffix always matches. |
| `bytes_count(source, byte)` | Count every occurrence of the target byte. |
| `bytes_find(source, byte)` | Return the zero-based offset of the first match or −1 if absent. The fold scans the entire view. |

For example, `bytes_count(hex"FF00FF", 255)` returns **2**. The
[value offset example](examples/value_offset.insi) locates the byte
immediately after the first colon. `value_offset("tag:abc:xyz")` returns
**4**. A trailing colon returns the length and a missing colon is an error.

## URL query components

[`percent_decode(source: [byte]) -> [int]`](url.insi) decodes one component
into a vector of unsigned byte values. Split the raw query into keys and
values **before** decoding, so that an encoded `%26` stays inside its value.
An input can have up to 64 bytes and must yield 1–32 bytes. Handle an
empty value separately because the launcher requires nonempty vectors.

| Input | Output | Meaning |
| --- | --- | --- |
| `"a+b%20c"` | `[97,43,98,32,99]` | Literal `+` stays a plus. Use `%20` for a space. |
| `"%2f%2B%25"` | `[47,43,37]` | Either case of hexadecimal letters works. |
| `"%C3%A9"` | `[195,169]` | The caller chooses how to interpret the bytes. |
| `"%00%FF"` | `[0,255]` | All byte values are supported. |
| `"%2541"` | `[37,52,49]` | The result is the literal sequence `%41`. Decoding happens once. |

Every `%` requires two ASCII hexadecimal digits. All other input bytes
pass through unchanged. The size calculation validates each escape before
subtracting two from the input length. A [cached view](../bootstrap/vector-cache/README.md)
stores the input offset for every fourth result byte. Each output lookup
then advances at most three positions from the nearest cached offset.
The eight declarations fill the stock function table, so invoke this
module directly. It does no network I/O or UTF-8 validation.

## Bounded JSON response bytes

[JSON helpers](json_ascii.insi) encode ASCII bytes and signed decimal
slots for the [calibrated JSON example](../examples/calibrated_json/README.md).
This uses one pure source library and a small checked model. The
stock file launcher produces byte lanes, and the caller copies them
into a JSON body with no network or host capability in InsiLang.

## Decode one compact calibration request

[`json_request_ascii.insi`](json_request_ascii.insi) reads a complete typed
calibration request from a byte view. It checks two printable tag characters,
canonical signed decimal input and exact JSON field boundaries. See the
[offline request/response example](../examples/json_exchange/README.md)
for the schema, rejected escapes, and lossless field transport. This is
not a general JSON parser.

## Run and verify the applications

| Module | Application | Input records |
| --- | --- | --- |
| [Numeric](numeric.insi) | [Scale and clamp a reading](examples/scale.insi) | [numeric.txt](examples/numeric.txt) |
| [Vector](vector.insi) | [Compute the integer mean](examples/mean.insi) | [vector.txt](examples/vector.txt) |
| [ASCII](ascii.insi) | [Classify a signed decimal reading](examples/reading.insi) | [ascii.txt](examples/ascii.txt) |
| [Bytes](bytes.insi) | [Find a value offset](examples/value_offset.insi) | [bytes.txt](examples/bytes.txt) |
| [URL](url.insi) | Decode individual query components | [url.txt](examples/url.txt) |

First [unpack and verify the launcher](../bootstrap/launcher/README.md#unpack-and-try-it)
as `./insi`. Run the following from the repository root on Linux x86-64.
The checks compose the first four applications and run the URL decoder
directly. Each invalid batch must fail at the second record
without publishing an output file.

```sh
(
    set -eu
    umask 077
    work=$(mktemp -d ./.insi-stdlib.XXXXXXXX)
    trap 'rm -rf -- "$work"' 0
    cp -- stdlib/numeric.insi stdlib/ascii.insi stdlib/vector.insi stdlib/bytes.insi \
        stdlib/url.insi stdlib/examples/*.insi stdlib/examples/*.txt "$work/"
    cd "$work"

    ../insi compose numeric.insi scale.insi scale_program.insi
    ../insi compose ascii.insi reading.insi reading_program.insi
    ../insi compose vector.insi mean.insi mean_program.insi
    ../insi compose bytes.insi value_offset.insi offset_program.insi
    ../insi run scale_program.insi numeric.txt numeric.out
    ../insi run reading_program.insi ascii.txt ascii.out
    ../insi run mean_program.insi vector.txt vector.out
    ../insi run offset_program.insi bytes.txt bytes.out
    ../insi run url.insi url.txt url.out
    printf '%s\n' 187 -188 1000 -1000 3 | cmp - numeric.out
    printf '%s\n' 'below zero' 'zero or above' -9223372036854775808 1 0 | cmp - ascii.out
    printf '%s\n' 6 2 -2 4096 -4096 11 -33554432 -1 528 | cmp - vector.out
    printf '%s\n' 1 0 0 1 1 0 1 1 2 0 1 0 -1 -1 4 0 63 | cmp - bytes.out
    printf '%s\n' '[97,43,98,32,99]' '[47,43,37]' '[195,169]' '[0,255]' '[37,52,49]' | cmp - url.out
    cat numeric.out ascii.out vector.out bytes.out url.out

    reject() {
        module=$1 records=$2 output=$3 rc=0
        ../insi run "$module" "$records" "$output" 2> error.txt || rc=$?
        test "$rc" -eq 2
        test ! -e "$output"
        grep -F 'Invocation record 2:' error.txt
    }
    printf '%s\n' 'scale_quality(125, 150, 100)' 'scale_quality(125, 150, 0)' > bad-number.txt
    printf '%s\n' 'reading_band("-42")' 'reading_band("-4.2")' > bad-ascii.txt
    printf '%s\n' 'sum_int([1,2])' 'dot_int([1], [2,3])' > bad-vector.txt
    printf '%s\n' 'bytes_find("", 0)' 'bytes_find("", -1)' > bad-find.txt
    printf '%s\n' 'bytes_count("a", 97)' 'bytes_count("a", 256)' > bad-count.txt
    printf '%s\n' 'value_offset("tag:ok")' 'value_offset("tag")' > bad-offset.txt
    printf '%s\n' 'percent_decode("ok")' 'percent_decode("%2G")' > bad-hex.txt
    printf '%s\n' 'percent_decode("ok")' 'percent_decode("x%2")' > short-escape.txt
    reject scale_program.insi bad-number.txt bad-number.out
    reject reading_program.insi bad-ascii.txt bad-ascii.out
    reject mean_program.insi bad-vector.txt bad-vector.out
    reject offset_program.insi bad-find.txt bad-find.out
    reject offset_program.insi bad-count.txt bad-count.out
    reject offset_program.insi bad-offset.txt bad-offset.out
    reject url.insi bad-hex.txt bad-hex.out
    reject url.insi short-escape.txt short-escape.out
)
```

The stock launcher accepts a 4,096-byte combined frame, up to 32 records
and a shared budget of 8,192 work units. Each input integer array contains
1–32 lanes from −4,096 to 4,096. Byte views can hold 0–64 bytes. Several
long records can exhaust the shared budget before the record-count limit.
A failure publishes no result file and leaves existing files untouched.
