# Offline catalog query

Filter a synthetic catalog of services and products by kind, availability
and inclusive price range. Sort by ID or integer price, then return one
requested page and the count of all matching items. The result is a
small deterministic JSON response suitable for testing catalog data
logic separately from a website or transport. It is not a deployed API,
search engine, shopping cart, authentication or payment service. No
network access, external catalog, customer records or database is involved.

## Compile and run

Use verified portable native and WASI compilers from a trusted checkout as
described in the [compiler guide](../../compiler/targets/README.md).
The [source composer](source) combines the existing pure InsiLang JSON,
UTF-8, output, integer map and ordered-set libraries with the query and
report source files. This direct composition reuses the flat library APIs
without copying them into namespaced package files. It does not claim a
package lock or general website compatibility. Use a fresh output path.

```sh
set -euo pipefail
test ! -e catalog-query && test ! -L catalog-query
tools/catalog-query/source | "$INSIC" > catalog-query
chmod 700 catalog-query
./catalog-query < tools/catalog-query/sample.json
```

For WASI Preview 1, with a verified WASI compiler and an existing compatible
WASI runner:

```sh
test ! -e catalog-query.wasm && test ! -L catalog-query.wasm
tools/catalog-query/source | "$WASI_RUNNER" "$INSIC_WASM" > catalog-query.wasm
"$WASI_RUNNER" catalog-query.wasm < tools/catalog-query/sample.json
```

Both return the [exact same JSON](expected.json). The six synthetic items
include three available services priced in the sample range. Sorting by
ascending price and choosing page 1 with page size 2 returns IDs 101 and
107 (both price 150,000 minor units), while `total` remains 3 and `pages`
is 2. The report is sorted before pagination; sorting ties never depend
on input order.

## Request contract

One UTF-8 JSON object with exactly `version`, `items` and `query` fields.
For example, the following returns one item from a synthetic catalog:

```json
{"version":"catalog-query-v1","items":[{"id":101,"kind":"service","title":"Desain dasar","price_minor":150000,"available":true}],"query":{"kind":"service","availability":"available","min_price":100000,"max_price":250000,"sort":"price_asc","page":1,"page_size":20}}
```

Each item has exactly five fields:

| Field | Accepted value |
| --- | --- |
| `id` | Unique integer ID 1 through 2,147,483,647. Duplicate IDs are refused across the entire catalog, even if one item would be filtered out. |
| `kind` | String `service` or `product`. |
| `title` | Nonempty JSON string, raw quoted token up to 258 bytes (including quotes). Decoded C0/C1 controls and DEL are refused; other admitted Unicode scalars are preserved. |
| `price_minor` | Integer 0 through 1,000,000,000 in a caller-defined common minor-unit convention. No rounding, tax or currency conversion. |
| `available` | JSON boolean, not a number or string. |

The `query` object has exactly seven required fields:

| Field | Accepted values |
| --- | --- |
| `kind` | `all`, `service`, or `product` |
| `availability` | `any`, `available`, or `unavailable` |
| `min_price`, `max_price` | Inclusive integer bounds from 0 through 1,000,000,000, with minimum ≤ maximum |
| `sort` | `id_asc`, `price_asc`, or `price_desc`; both price directions break ties by ascending ID |
| `page` | One-based integer 1 through 1,000,000 |
| `page_size` | Integer 1 through 100 |

The catalog has at most 512 items and 61,440 input bytes. The JSON parser
uses at most 8,192 scratch words. An empty array is valid. Unknown keys,
missing/duplicate required fields, invalid field types, excessive document
metadata and out-of-range numbers are refused. A filtered-out item still
has to satisfy the complete input contract. The title is opaque display
text, not HTML: literal and escaped JSON spellings of the same admitted
Unicode scalars are decoded and emitted as canonical JSON text. A caller
must apply the appropriate escaping for any later non-JSON rendering.
There is no locale collation, full-text searching, Unicode normalization,
category hierarchy, fuzzy matching or personalized recommendation here.

## Response

The response is one compact JSON object and a final LF. It contains:

- `version`: `catalog-query-v1`.
- `total`: number of matching items before pagination.
- `page`, `page_size`: requested pagination values.
- `pages`: total number of pages, zero if there are no matches.
- `count`: number of items returned on this page.
- `items`: the selected items, each with ID, kind, title, integer price and
  availability, in the specified stable order.

A requested page beyond the last page returns an empty `items` array and
`count: 0` without an error. `total` and `pages` still describe all matches.
The tool returns exit status zero for all valid queries. No report is emitted
until the complete catalog and query have been admitted.

Refusals write `CATALOG-E<code> item <n>` to stderr, exit 2 and produce no
stdout. Item positions are one-based within the input array; zero denotes
an input-wide/query refusal. The portable runtime's transport input limit
is separate and can reject larger inputs before an application diagnostic.

| Code | Meaning |
| ---: | --- |
| 1 | Invalid JSON, parse bound, version or top-level schema |
| 2 | Input exceeds 61,440 bytes |
| 3 | Query object does not have exactly seven fields |
| 4 | Invalid, missing or ambiguous query criterion |
| 5 | Item object does not have exactly five fields |
| 6 | Invalid or missing item ID |
| 7 | Invalid or missing kind/title |
| 8 | Invalid or missing item price |
| 9 | Invalid or missing availability |
| 10 | Repeated item ID |
| 11 | Internal collection-state refusal |
| 12 | More than 512 items (reports item 513) |

## Implementation and bounds

`filter.insi` validates the complete query and catalog with the existing
JSON node iterator. A fixed integer map registers every unique ID and its
JSON node; only matching IDs enter the ordered set. Price orders use the
compound integer key `price * 2^31 + id` (descending price uses
`(1,000,000,000 − price) * 2^31 + id`). Every admitted key is unique and
below 2.15 × 10^18, within signed 64-bit range. The ID remainder recovers
the original item. Ordered index access narrows the result to the requested
page without a second list or full output copy.

The layout reserves 8,192 JSON words, 2,052 integer-map words, 514 ordered
set words and seven query words, for 10,765 scalar scratch words (86,120
bytes). This is a fixed scratch reservation, not measured process memory;
the usual portable runtime, stack, input, output and executable are separate.
The hash map has bounded probe work. The compact sorted array used for
matches requires O(m²) worst-case total insertion work for `m ≤ 512`,
with O(1) page index lookup. This limited catalog design deliberately
prefers bounded, compact local storage and reproducible ordering; it does
not claim large-scale indexed search or general production performance.
Maximum output contains 100 selected items, within the portable output
buffer. There is no file or network transport inside the application.

## Verify

```sh
bash tools/catalog-query/test.sh "$INSIC" "$WASI_RUNNER" "$INSIC_WASM"
```

For native-only verification, run the same command with only `"$INSIC"`.

The tests replay independently verified frozen synthetic reference data
from `conformance.tsv`. The suite compares deterministic complete native and WASI compilations,
exact responses for 46 reference cases and 38 precise refusals on both
targets, inclusive bounds and integer extremes, stable price ties, paging,
permuted catalog order, escaped/literal Unicode equivalence, malformed
criteria and items, duplicate IDs even after filtering, exact byte bounds,
and a full 512-item synthetic catalog (49,788 input bytes). No Insimen
production services, products or customer data are used or modified.

The conformance table contains only inert records: ordinal, expected exit
status, and base64-encoded input, stdout and stderr (a dash denotes zero
bytes). Each record was checked against the previous independent reference
model on native and WASI before freezing its exact bytes. The existing Bash adapter compares the exact byte and status results for
every case without a Python runtime. The previous independent case
generator is not executed by this replay.
