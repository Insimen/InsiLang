# JSON documents

Parse a UTF-8 document once, then follow keys and array indices. Each node is a scalar
handle in caller-selected scratch space. The parser keeps the original bytes in place;
a string, a decimal, and an array each use one eight-byte slot, with additional slots
for keys and nested values.

## Try it

From the repository root, set `INSIC` to a verified [portable
compiler](../../compiler/targets/README.md) for your host. On Linux:

```sh
set -euo pipefail
bin=$(mktemp ./order.XXXXXXXX)
cat stdlib/native/io.insi stdlib/native/utf8.insi stdlib/native/utf8_text.insi \
    stdlib/json/parse.insi stdlib/json/query.insi examples/json/order.insi \
    | "$INSIC" > "$bin"
chmod 700 "$bin"
"$bin" < examples/json/order.json
rm "$bin"
```

The [order reader](../../examples/json/order.insi) prints the decoded
customer name `José`, a tab and the first quantity `8`. Its query is:

```insi
    let order = json_parse(0, n, 0, 1024)
    let customer = json_key(order, "customer")
    let name = json_key(customer, "name")
    let item = json_at(json_key(order, "items"), 0)
    let units = json_integer(json_key(item, "units"), -1)
```

## Parse and retain

`json_parse(first, count, base, slots)` accepts an existing input range
`[first, first + count)` within the first 65,536 bytes. Input outside
that range is ignored. The native `bytes` check traps if the supplied
range extends past the actual input. The caller owns the scratch range
`[base, base + slots)` inside slots 0 through 65,535. Use separate ranges
to keep multiple documents live. A parse attempt invalidates all handles
in its range, including on failure.

A successful parse returns the root node. Zero means invalid JSON,
unsupported limits or insufficient slots. The parser consumes three
header slots plus one per value, container or key. For example,
`{"x":[1,2]}` needs eight slots (64 bytes). After success,
`json_after(root) - base` gives the exact number of slots used.
Open containers hold their parent links until the matching closing
delimiter. Deep input therefore needs no recursive calls per nesting
level. Parsing is linear in input bytes and allocates no vectors or heap
objects. The runtime still reserves its usual input, scratch, stack and
output areas. Omit `query.insi` for validation and kind checks alone.

The parser requires one value, allowing surrounding JSON whitespace.
It rejects malformed numbers, trailing commas, trailing data, unescaped
control bytes, malformed UTF-8, unpaired surrogate escapes and a leading
byte order mark. Decimal and exponent spellings remain intact.

## Query

Only pass live handles from the same document or the missing handle
`0`. Missing values can be passed through a chain of queries. A real
JSON `null` has a positive handle.

| Function | Result |
| --- | --- |
| `json_kind(node)` | 0 missing, 1 null, 2 false, 3 true, 4 number, 5 string, 6 array, 7 object. |
| `json_key(object, key)` | Value for exactly one matching decoded UTF-8 key. Missing, duplicate or wrong type returns 0. Equality is case sensitive without normalization. |
| `json_at(array, index)` | Zero-based element or 0 for an invalid index or type. |
| `json_count(parent)` | Number of immediate elements or members, including duplicate keys. Scalars and missing nodes give 0. |
| `json_first(parent)`, `json_next(parent, child)` | Walk array elements or object keys in constant time per step. End gives 0. For a live object key, its value is `child + 1`. |
| `json_raw(node)` | Borrow the original token bytes including quotes or delimiters, excluding exterior whitespace. Missing gives an empty view. |
| `json_equals(node, text)` | Compare a decoded string against UTF-8 bytes without copying. Wrong types give 0. |
| `json_boolean(node, fallback)` | 0 or 1 for a boolean, otherwise the fallback. |
| `json_is_integer(node)` | 1 only for a plain integer in the signed 64-bit range. |
| `json_integer(node, fallback)` | Exact signed integer or the fallback for overflow, fractions, exponents and other types. |
| `write_json_text(index, node)` | Write a decoded string to the output buffer and return the next offset. Other types fail. Control bytes, including NUL, are preserved. |

Use direct iteration for large collections. Counting and key lookup
scan siblings, skipping nested values in one step. Repeated indexing
from the beginning of an array can take quadratic time. The parser
preserves duplicate keys for iteration. A lookup for `"a"` in
`{"a":1,"\u0061":2}` returns 0 because both keys decode to the same
text. Use [the string writer](../native/web.md) to quote UTF-8 bytes
when creating JSON. Decoded strings need context-specific escaping
before inclusion in HTML or logs.

The [test workflow](../../.github/workflows/json.yml) exercises queries,
scratch reuse, invalid inputs, 32,768 levels of nesting, 32,767 array
elements and full input buffers. The language runtime's ordinary call,
input and output limits still apply.

## Strict typed members (optional)

Include `member.insi` after `query.insi` for applications that must
distinguish an omitted optional field from duplicate decoded keys. The
existing `json_key` intentionally retains its original behavior.

`json_member_status(object,key)` returns a positive live value handle for
exactly one matching decoded key, 0 when absent, −1 for duplicate decoded
keys, and −2 for a non-object/missing parent or invalid UTF-8/oversize key.
The caller must supply a live handle from its own parsed document (or 0);
fabricated scratch indexes and stale handles are outside the contract.
The function does not authenticate handle provenance.

`json_member_typed(object,key,expected,required)` additionally accepts
expected selectors 1–7 (exact `json_kind` values), 8 (either Boolean), and
9 (a plain integer in the signed 64-bit range). The required flag is 0
or 1. It returns the same live handle on success; absent optional returns
0, missing required returns −3, wrong kind returns −4. Invalid selector
or required flag returns −2; duplicates remain −1 even for optional fields.
A real null is a positive value handle, not missing. Decimal/exponent
spellings and integer overflow do not satisfy selector 9. Invalid
arguments take precedence over membership; duplicates are not silently
resolved.

Matching is exact decoded UTF-8, case-sensitive, with no normalization.
The optional helper scans the object's immediate members using the
existing subtree-skip parser metadata and bounded batches. It does not
allocate, copy input, write output or modify scratch. Repeated field
lookups can rescan an object. It is a local field admission primitive,
not a complete schema engine: unqueried fields and duplicates are not
globally rejected, there is no validation of external authority or trust,
and no transport is provided. Only the supplied field is checked.
