# CSV records and field quoting

Use [csv.insi](csv.insi) before the application's entry point. It reads
immutable byte views, returns bounded per-record field metadata, copies
decoded field bytes and produces minimally quoted CSV fields. It is an
RFC-4180-style byte-oriented subset for ordinary CSV datasets, not a
spreadsheet importer or a CSV file-system/network interface.

## Record reader

Reserve 264 consecutive caller-owned scalar slots at `base`, from
0 through 65,272. The source is a byte view up to 65,536 bytes; offsets
are relative to that view, including when it is a subview.

| Call | Result |
| --- | --- |
| `csv_record(source,start,base)` | 1: one record parsed; 0: end of view; negative: refusal |
| `csv_count(base)` | Number of fields in the last successful record |
| `csv_next(base)` | Offset of the next record (or end of view) |
| `csv_field_length(base,index)` | Decoded byte length of the field; zero-based index |
| `csv_copy_field(source,base,index,out)` | Next output offset after decoding one field, or negative |

The metadata and accessors are valid only after a successful record call,
until the scratch slots are changed or reused. `csv_count`, `csv_next` and
`csv_field_length` return -1 when no successful record is available or the
argument is out of range. Copy from the same source view that was parsed.

A successful record advances the cursor. Start at zero, then call
`csv_record` with `csv_next(base)` until it returns zero. For example:

```insi
fn main(n)
    let source = bytes(0,n)
    let status = csv_record(source,0,0)
    if status==1
        let end = csv_copy_field(source,0,0,0)
        if end<0
            fail "CSV field copy refused."
        else
            end
    else
        if status==0
            0
        else
            fail "CSV record refused."
```

With input `"ACME, Inc.",12` this prints `ACME, Inc.`.

## Exact dialect and bounds

- Comma fields, double-quoted fields and doubled quotes inside a quoted
  field are supported. Quotes may begin only at the start of a field;
  after a closing quote only comma, line ending or end of view is allowed.
  No whitespace is trimmed.
- LF and CRLF end records outside quotes. A bare CR outside quotes is an
  error. CR, LF and CRLF inside quotes are preserved as field bytes.
- A final record may omit its line ending. Empty input has zero records;
  a physical blank record has one empty field. Consecutive or trailing
  commas produce empty fields. A trailing record delimiter produces no
  extra record. Quoted empty fields are valid.
- Printable ASCII, TAB and bytes 128–255 are preserved; other control
  bytes and DEL are rejected. Non-ASCII bytes are opaque, not validated
  UTF-8. No BOM removal, encoding detection or spreadsheet interpretation
  is performed. A header is an ordinary record; callers enforce their
  own schema and equal field counts if required.
- Maximum 64 fields per record, 4,096 decoded bytes per field, and
  32,768 encoded bytes per record including its line ending. A quoted
  field may need up to 8,194 encoded bytes including surrounding quotes.

The parser returns these negative statuses:

| Status | Meaning |
| --- | --- |
| -1 | Invalid argument, scratch reservation, cursor or source bound |
| -2 | Malformed CSV syntax or forbidden byte |
| -3 | Record, field count or decoded field-size limit |

An invalid record does not modify the output buffer. It may change the
reserved scratch slots; no successful record metadata remains available
at that base. Field descriptors contain raw content start/end offsets
(excluding surrounding quotes), decoded length and a quoted flag. The
implementation scans bounded blocks and uses fixed scalar metadata,
without allocating vector fields or copying the source record.

## Field writer

`csv_write_field(source,out)` writes a single minimally quoted field and
returns the next free output offset. It doubles internal double quotes
and adds surrounding quotes when the field has a comma, double quote,
CR or LF. It preserves other admitted field bytes. Source length must
not exceed 4,096 bytes. The output is bounded by the portable 1 MiB buffer.

Compose record delimiters using the existing [buffered output
writers](README.md#buffered-output); include `io.insi` before this module
if using those helpers. To produce one two-field record:

```insi
fn main(n)
    let first = csv_write_field("SKU",0)
    let comma = write_byte(first,44)
    let second = csv_write_field(bytes(0,n),comma)
    if second<0
        fail "CSV field refused."
    else
        write_lf(write_byte(second,13))
```

An empty field needs no quotes. To distinguish a standalone single
empty field from an empty file, append a record delimiter. The library
writes one field, not an entire transactional record; callers compose
their own separators and check each returned position.

Both the writer and decoded-field copier validate the complete field and
output range before writing any bytes. They return -1 for invalid arguments
or capacity, -2 for malformed/forbidden input or an inconsistent field
descriptor, and the writer returns -3 for the field-size limit.

## Verification

Run `bash compiler/tests/test-csv.sh /path/to/insic-linux-x64` with Python
3 installed for the independent synthetic-data oracle, or
`bash compiler/tests/test-csv.sh /path/to/wasi-run /path/to/insic.wasm`.
The tests compare decoded records against Python's CSV reader and writer,
using the explicitly documented dialect differences; they check syntax and
size refusals, boundary inputs, nonzero source subviews, scratch guards,
and unchanged output on rejected writes. Application logic and library
implementation are pure InsiLang. The Python oracle is test-only.
