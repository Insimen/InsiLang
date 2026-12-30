# Named records

[records.insi](records.insi) turns a schema into InsiLang functions before the build.
The caller owns the storage and reserves one slot per field. Records need no runtime
name table, heap, vector, or garbage collector.

```text
record Item(id: uint, price: uint, quantity: uint, taxable: bool)
record Sale(item_id: uint, units: byte, total)
```

```insi
fn receive(units)
    let end = Item_slots(20)
    let item = Item_init(Item_at(0, end, 3), 101, 125, 30, 0)
    Item_set_quantity(item, Item_get_quantity(item) + units)
```

The schema is a separate build input. Include the generated source before
the application code. Changing a field's position changes both the memory
layout and the positional constructor arguments. Rebuild the application
after editing a schema.

## Build the inventory example

Run these commands from the repository root in Bash on Linux x86-64.
On Linux ARM64 use `seed=insic-arm64`. The same sources can also be
compiled with the [other portable compilers](../targets/README.md).

```sh
set -euo pipefail
work=$(mktemp -d)
seed=insic-linux-x64
tr a-f A-F < "compiler/seeds/$seed.hex" | basenc --base16 --decode > "$work/$seed"
grep -F "  $seed" compiler/seeds/SHA256SUMS | (cd "$work" && sha256sum --check)
ic="$work/$seed"
chmod 700 "$ic"
cat stdlib/native/io.insi compiler/records/records.insi | "$ic" > "$work/records"
chmod 700 "$work/records"
"$work/records" < examples/records/inventory.records > "$work/generated.insi"
cat stdlib/native/io.insi "$work/generated.insi" examples/records/inventory.insi > "$work/app.insi"
"$ic" < "$work/app.insi" > "$work/inventory"
chmod 700 "$work/inventory"
printf '\003\002' | "$work/inventory"
```

The [example](../../examples/records/inventory.insi) takes two binary
quantities, stores two items and two sales in 14 slots (112 bytes), and
writes the ID, units sold, total in cents and remaining stock. The second
item has a 5% sales tax. Orders exceeding stock fail before stdout drains.

```text
101	3	375	27
202	2	840	10
```

For smaller releases, [remove unused functions](../tools/README.md) after
the full program compiles. In the same shell run

```sh
cat stdlib/native/io.insi compiler/tools/trim.insi | "$ic" > "$work/trim"
chmod 700 "$work/trim"
"$work/trim" < "$work/app.insi" | "$ic" > "$work/small"
chmod 700 "$work/small"
printf '\003\002' | "$work/small" | cmp - <(printf '\003\002' | "$work/inventory")
wc -c "$work"/{records,inventory,small}
```

With the portable Linux x86-64 compiler the build tool occupies 8,851
bytes. The example drops from 5,704 to 4,293 executable bytes after trimming.
These file sizes exclude the compiler and the virtual memory reserved by
the [portable runtime](../native.md#linux-x86-64-target).

## Schema and memory contract

Declare one or more records, each with one to seven comma-separated fields.
An optional type after a colon selects the range checked on construction and
assignment. All arguments are signed 64-bit scalars in generated code.

| Type | Accepted values |
| --- | --- |
| `int` or omitted | −2⁶³ through 2⁶³−1 |
| `uint` | 0 through 2⁶³−1 |
| `byte` | 0 through 255 |
| `bool` | 0 or 1 |

Record and field names start with an ASCII letter. Continue with letters
or digits. Fields may also contain underscores. A record name and any
one of its field names may total up to 43 bytes, leaving room for
`_get_` or `_set_`. Names are case sensitive. Spaces, tabs, line breaks
and `//` line comments may separate tokens. Invalid schemas produce a
diagnostic on stderr with the zero-based parser position and no stdout.

For a record named `Item`, the generator reserves these function names.

| Function | Result |
| --- | --- |
| `Item_slots(count)` | Number of scratch slots required for the requested number of rows. Zero is allowed. |
| `Item_at(first, limit, index)` | Start slot of a complete row in the half-open region from `first` to `limit`. The index is zero-based. An incomplete trailing row is inaccessible. |
| `Item_init(slot, ...)` | Checks the complete span and every value before storing fields in declaration order. Returns the start slot. |
| `Item_get_price(slot)` | Current field value. One getter is generated per field. |
| `Item_set_price(slot, value)` | Checked new value. One setter is generated per field. |
| `Item_check(slot)` | Internal span check. Returns the start slot. |

Use `Item_at` to obtain slots within the region your program owns. Pass
those slots to the constructor and accessors. They check the full row
against the 65,536-slot arena. A slot is an integer and carries no region
or type information. Keep regions disjoint, initialize each row before
use and avoid direct writes that would bypass the field checks. Invalid
regions, indices, values and spans terminate the program with status 2.

The portable compiler accepts 65,536 bytes and 512 top-level declarations per complete
program. Each record generates four functions plus two per field. The
generator retains its own conservative 256-function bound, reserves one function for
`main`, and rejects output over the portable source limit. Leave additional space for other functions and
libraries. [Layout tests](../tests/records-layout.insi) exercise signed
extremes, the last usable slot, adjacent rows and all field types.
