# A sales report from JSON

[The sales program](sales.insi) groups JSON sales by product ID and writes a
tab-separated report in revenue order. Ties keep the order in which products first
appeared. Prices and totals use integer cents: three units at 125 cents and one at 130
cents total 505 cents, printed as `5.05`.

| id | units | revenue |
| ---: | ---: | ---: |
| 202 | 2 | 8.40 |
| 101 | 4 | 5.05 |
| 303 | 2 | 2.06 |

The [schema](sales.records) defines three unsigned fields. The
[record generator](../../compiler/records/README.md) produces checked
functions at build time. The [JSON index](../../stdlib/json/README.md)
holds offsets into the original input. A [map](../../stdlib/collections/README.md)
locates each accumulated record. A min-heap sorts by negative revenue.
The main loop follows direct children without re-indexing the array.

## Run it

From the root of a trusted checkout, run these commands in Bash on Linux.
Use `seed=insic-arm64` on Linux ARM64. The generated source can also
be used with the [other targets](../../compiler/targets/README.md).

```sh
set -euo pipefail
seed=insic-linux-x64
work=$(mktemp -d)
tr a-f A-F < "compiler/seeds/$seed.hex" | basenc --base16 --decode > "$work/$seed"
grep -F "  $seed" compiler/seeds/SHA256SUMS | (cd "$work" && sha256sum --check)
ic="$work/$seed"
chmod 700 "$ic"
cat stdlib/native/io.insi compiler/records/records.insi | "$ic" > "$work/records"
cat stdlib/native/io.insi compiler/tools/trim.insi | "$ic" > "$work/trim"
chmod 700 "$work/records" "$work/trim"
"$work/records" < examples/general/sales.records > "$work/product.insi"
cat stdlib/native/{io,utf8,utf8_text}.insi stdlib/json/{parse,query}.insi \
    stdlib/collections/{map,heap}.insi "$work/product.insi" examples/general/sales.insi > "$work/app.insi"
"$ic" < "$work/app.insi" > "$work/full"
"$work/trim" < "$work/app.insi" | "$ic" > "$work/sales"
chmod 700 "$work/sales"
"$work/sales" < examples/general/sales.json | tee "$work/report.tsv"
cmp "$work/report.tsv" examples/general/sales.tsv
wc -c "$work"/{full,sales}
```

Only the final program is needed to run reports. The Linux x86-64
executable occupies 27,147 bytes before [trimming](../../compiler/tools/README.md)
and 22,518 bytes afterward. The trimmed WASI module occupies 13,476 bytes.

## Data and memory limits

Each row requires a nonnegative integer `id`, positive integer `units`
and nonnegative integer `cents`. Missing, repeated or out-of-range
required fields fail. Additional fields are ignored. The sample accepts
at most 1,024 distinct products. Signed 64-bit arithmetic overflow stops
the program before stdout is drained.

The document uses at most 16,384 scratch slots. The map, records and
heap start immediately after its last live node and use 4,100, 3,072
and 2,050 slots respectively. These regions fit within 26,606 slots
(212,848 bytes) at maximum capacity. This budget excludes the input,
output, code and call stack. No garbage collector or dynamic allocation
is needed. A new invocation starts with fresh storage.
