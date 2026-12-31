# Offline bounded CSV report

Convert a small, synthetic item-count table into a deterministic UTF-8 JSON
report. The report keeps each item name and signed count, orders the rows
by numeric ID and calculates the total count. It is intended as a practical
example of composing the existing InsiLang CSV, UTF-8, decimal, JSON escaping
and fixed-capacity collection modules. It is not a spreadsheet engine,
database importer, accounting system or network service.

## Compile and run

Use verified native Linux x64 and WASI Preview 1 compilers from the
[compiler target guide](../../compiler/targets/README.md). The
[source composer](source) combines the flat library modules and application
modules without modifying them. Use trusted source and fresh output paths.

```sh
set -euo pipefail
test ! -e csv-report && test ! -L csv-report
tools/csv-report/source | "$INSIC" > csv-report
chmod 700 csv-report
./csv-report < tools/csv-report/sample.csv
```

For WASI, using an existing compatible local runner and verified compiler:

```sh
test ! -e csv-report.wasm && test ! -L csv-report.wasm
tools/csv-report/source | "$WASI_RUNNER" "$INSIC_WASM" > csv-report.wasm
"$WASI_RUNNER" csv-report.wasm < tools/csv-report/sample.csv
```

Both produce the [same compact JSON](expected.json) followed by LF. The
sample contains three synthetic rows with a quoted comma, a doubled quote
and non-ASCII UTF-8, with counts −2, 1 and 6.

## Fixed input schema

The input is exactly one UTF-8 CSV table. Its required first record is
`id,name,count`, in that order, with case-sensitive names (CSV-quoted
headers with the same decoded names are accepted). A header-only table
is a valid empty report.

- `id`: positive integer, from 1 through 2,147,483,647. One to ten ASCII
  digits; no sign, spaces or punctuation. Leading zeros within the lexical
  limit are allowed and duplicates are rejected by numeric value.
- `name`: a nonempty UTF-8 string with 1–256 decoded bytes. No trimming,
  normalization or encoding detection. Whitespace-only names are accepted.
  Commas, doubled quotes, LF, CRLF and CR within quoted fields are supported;
  the JSON writer escapes these controls, TAB, quote and backslash as
  required. Other control-byte restrictions follow the CSV library.
- `count`: signed integer from −1,000,000 through 1,000,000, with one to
  seven ASCII digits and an optional single leading minus. No plus sign,
  separators, spaces, decimal point or exponent. Leading zeros within
  the limit, negative zero and CSV-quoted numeric fields are accepted.
- Exactly three fields in each data record. No additional columns,
  optional fields, blank records, duplicate ID or UTF-8 BOM removal.
- LF and CRLF record boundaries; the final record may omit its line
  ending. A trailing record delimiter does not add a blank row. A quoted
  field may contain line endings, so diagnostic record numbers count
  logical data records rather than physical text lines.

The complete input is bounded to 61,440 bytes, including the header and
record delimiters, and up to 256 data records. The existing
[CSV parser](../../stdlib/native/csv.md) also bounds fields and records;
the tool imposes stricter application-specific limits. The entire immutable
UTF-8 view is validated before parsing, including those bytes not retained
in the output report. No external data or real inventory is required.

Successful output has `version` equal to `csv-report-v1`, an `items`
array of objects with `id`, `name` and `count`, and a `totals` object
with `rows` and the signed sum `count`. Items are sorted by ascending
numeric ID. Different input ordering, legal quoting and LF/CRLF record
delimiters that preserve field contents yield the same output bytes.
The program deliberately does not infer dates, currency, types, locale,
spreadsheet formulas or a dynamic schema.

## Refusals

The entire table is admitted before emitting any stdout report. Application
refusals exit 2 and emit `CSV-REPORT-E<code> record <n>` to stderr. Record
numbers are one-based for data rows and zero for input-wide or header
refusals. The separate portable runtime may reject an oversized transport
before the application's diagnostic is produced.

| Code | Meaning |
| ---: | --- |
| 1 | More than 61,440 input bytes |
| 2 | Invalid UTF-8 anywhere in the input |
| 3 | Missing, malformed or mismatched header |
| 4 | Malformed CSV data record or parser bound exceeded |
| 5 | Data row does not contain exactly three fields |
| 6 | ID lexical or numeric bound violated |
| 7 | Name is empty or exceeds 256 decoded bytes |
| 8 | Count lexical or numeric bound violated |
| 9 | Duplicate numeric ID |
| 10 | Internal collection or descriptor inconsistency |
| 11 | More than 256 data records (record 257) |

## Resource bounds and implementation

Admission uses the existing CSV record-reader, recoverable UTF-8 validator,
bounded decimal parser, integer map and ordered set. The CSV parser's
documented raw interior metadata is accessed through its field-slot helper;
name bytes stay in the original immutable input. The report collapses doubled
quotes exactly once and uses the existing native JSON byte writer for escaping.
The bounded name fold splits longer raw spans and carries quote state across
the split. Only the application source is added; the library modules and
compiler remain unchanged.

There are 2,575 scalar scratch words (20,600 bytes): 264 CSV words,
1,028 map words, 258 set words, 1,024 row words and one sum. This is explicit
application scratch reservation, **not** total runtime RAM or RSS. A
signed count sum is bounded by ±256,000,000. Name escaping uses at most six
output bytes per raw input byte; at 61,440 input bytes plus less than
32,768 bytes of fixed report structure and numeric overhead, the complete
output is below the portable one-mebibyte buffer.

Only stdin, stdout and diagnostics are used; no filesystem access,
database, network, real data, concurrency, spreadsheet import,
general CSV schema inference or financial correctness is claimed.

## Verify

```sh
bash tools/csv-report/test.sh "$INSIC" "$WASI_RUNNER" "$INSIC_WASM"
```

For native-only verification, run the same command with only `"$INSIC"`.

The script builds each target twice and compares the complete output bytes
of the compiled binaries. It then compares the exact sample and runs 33
synthetic valid reports and 40 precise refusals per target from the
independently verified frozen reference data in `conformance.tsv`. Coverage includes quoted Unicode,
escaped quotes across a fold boundary, tabs and embedded CRLF, numeric
bounds, empty and signed reports, deterministic ordering, maximum signed
totals, 256 rows, the exact 61,440-byte input boundary, malformed UTF-8 and
duplicate IDs. Both native and WASI must return identical successful report
bytes and exact diagnostics without partial stdout.

The conformance table contains only inert records: ordinal, expected exit
status, and base64-encoded input, stdout and stderr (a dash denotes zero
bytes). Each record was checked against the previous independent reference
model on native and WASI before freezing its exact bytes. The existing Bash adapter compares the exact byte and status results for
every case without a Python runtime. The previous independent case
generator is not executed by this replay.
