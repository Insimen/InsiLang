# Editor protocol helpers

`lsp-frame.insi` reads the bounded base protocol used by the Language Server
Protocol (LSP). Use it as a front end for an editor transport. It does not
implement a language server, JSON-RPC dispatch, diagnostics, editor plugins,
stream I/O or a JSON parser. To verify the body as JSON, use the existing
[JSON parser](../json/README.md) separately.

The separate [local editor adapter](../../tools/editor/README.md) provides
diagnostics, document symbols and line-only folding ranges, using these
helpers for a single-buffer native stdio lifecycle.

## API

Include `stdlib/native/utf8.insi`, then `stdlib/editor/lsp-frame.insi`,
then the application. Both are pure InsiLang modules.

| Function | Result |
| --- | --- |
| `lsp_frame(first, count, cap)` | Positive metadata for one complete frame; `0` incomplete; `-1` malformed or invalid arguments; `-2` header/payload limit exceeded. |
| `lsp_body_offset(meta)` | Body offset relative to `first`, or `-1` for nonpositive metadata. |
| `lsp_body_length(meta)` | Exact UTF-8 body byte count, or `-1` for nonpositive metadata. |
| `lsp_frame_size(meta)` | Bytes consumed by the complete frame, including its header, or `-1` for nonpositive metadata. |

Call the offset and size functions only with a result from `lsp_frame`.
`first` and `count` describe a range within the original input, with
`first + count <= 65536`; the input must actually contain that range.
The checked `bytes` view traps if the range exceeds the actual input.
The caller supplies a payload limit `cap` from 1 to 64,512 bytes.
The ASCII header, including its terminating empty line, is at most 1,024
bytes. The largest header and body together fit the portable 65,536-byte
input area. This is a local limit, not an LSP-wide size limit.

A complete frame requires exactly one `Content-Length` with an unsigned
positive decimal byte count. A single `Content-Type` is optional. If present,
this implementation accepts the two canonical forms
`application/vscode-jsonrpc; charset=utf-8` and
`application/vscode-jsonrpc; charset=utf8` (ASCII case-insensitive).
Field names are case-insensitive; spaces or tabs around values are permitted.
Unknown fields, duplicate fields, unsupported MIME/charset spellings, bare LF,
invalid decimal digits and malformed UTF-8 are rejected. Header limits include
leading zeroes and whitespace; invalid or oversize headers may be reported
before the sender finishes the frame. No content-based resynchronization is
attempted after an error. Discard the malformed connection or reset the
caller-owned input according to its transport policy.

The parser uses bounded scalar scans and the existing UTF-8 validator. It
returns metadata for the original input range without copying payloads,
allocating scratch-table slots, or generating a decoded string. The portable
runtime still reserves its usual input, output, stack and scratch areas.

## Example

The caller receives a byte buffer. If one frame is complete, it can retain
any trailing bytes and pass them to `lsp_frame` with an adjusted range.

```insi
fn main(n)
    let frame = lsp_frame(0, n, 64512)
    if frame > 0
        write_bytes(0, bytes(lsp_body_offset(frame), lsp_body_length(frame)))
    else
        fail "Incomplete or invalid LSP frame."
```

For this printing example, include `stdlib/native/io.insi` first. For a
long-running transport, the host owns buffering, matching actual read sizes,
and receiving the next fragment. The portable command reads bounded input;
this helper is not itself an incremental stream reader.

Verify on a trusted checkout:

```sh
bash compiler/tests/test-lsp-frame.sh "$INSIC"
bash compiler/tests/test-lsp-frame.sh "$WASI_RUNNER" "$INSIC_WASM"
```

The suite checks header case and whitespace, UTF-8 byte counts, all strict
prefixes of a sample frame, multiple complete/incomplete frames, duplicate
headers, malformed framing, unsupported charset and exact size limits.

## Default LSP UTF-16 positions

[`lsp-position.insi`](lsp-position.insi) maps byte offsets in a UTF-8
source document to zero-based line and UTF-16 code-unit column positions,
and maps those positions back to byte offsets. This is useful when adapting
compiler byte-based diagnostics to an editor using the default LSP position
encoding. It does not convert the compiler's diagnostics automatically or
negotiate other position encodings.

Include `stdlib/native/utf8.insi` before `stdlib/editor/lsp-position.insi`,
then the application. Supply the exact UTF-8 source document as a `[byte]`
view, not the LSP header or JSON-escaped document representation. The input
view can hold at most 65,536 bytes. No file access or stream transport is
performed by this module.

| Function | Result |
| --- | --- |
| `lsp_utf16_position(data, offset)` | Packed line/column for a valid zero-based byte offset, or `-1`. |
| `lsp_position_line(position)` | Zero-based line from a returned position, or `-1` on failure. |
| `lsp_position_column(position)` | Zero-based UTF-16 code-unit column from a returned position, or `-1` on failure. |
| `lsp_utf16_offset(data, line, column)` | Exact byte offset for an existing editor position, or `-1`. |

Both directions validate the entire document, including bytes following the
requested position. Ordinary Unicode scalars occupy one UTF-16 code unit;
supplementary-plane scalars occupy two. Combining marks, tabs and NUL bytes
are counted as scalars, not display cells. LF, CRLF and lone CR each count as
one line break and reset the column. The ending byte offset and the start of
an empty trailing line are valid. The empty document has a single position
at line 0, column 0. Invalid UTF-8, negative or out-of-range offsets/positions,
continuation-byte interiors, the middle of a UTF-16 surrogate pair, and the
middle of a CRLF sequence return `-1`. Positions past a line end are **not**
clamped: this strict conversion refuses them; a host may apply a protocol's
clamping policy separately. The mapping does not perform grapheme or visual
cursor measurement.

For example, in the text `Aé😀`, byte offset 3 maps to line 0, column 2;
byte offset 7 maps to line 0, column 4. Column 3 is rejected because it
would split the supplementary scalar's UTF-16 representation.

```insi
fn main(n)
    let source = bytes(0, n)
    let position = lsp_utf16_position(source, n)
    if position < 0
        fail "Invalid source document."
    else
        let next = write_int(0, lsp_position_line(position))
        write_int(write_byte(next, 44), lsp_position_column(position))
```

For the printing example include `stdlib/native/io.insi` first. Each query
uses linear time and scalar accumulators after whole-document validation.
It copies no document bytes, creates no line table and uses no scratch-table
slots. For many queries against a larger document, a host may construct a
separate bounded line index. The portable runtime still reserves its normal
input, output, stack and scratch areas.

```sh
bash compiler/tests/test-lsp-position.sh "$INSIC"
bash compiler/tests/test-lsp-position.sh "$WASI_RUNNER" "$INSIC_WASM"
```

Tests exercise round-trip boundaries, UTF-8 validation including malformed
suffixes, combining marks, astral characters, line break variants, invalid
positions and the 65,536-byte maximum, including line and column 65,536.

## Strict single UTF-16 edit

[`lsp-edit.insi`](lsp-edit.insi) validates one replacement against a UTF-8
document and emits the new bytes to a separate portable output buffer.
Include `utf8.insi`, `lsp-position.insi`, then `lsp-edit.insi`. Both views
are immutable source bytes; the helper does not retain or change a document.

* `lsp_utf16_edit_size(data, replacement, first_line, first_col, last_line, last_col, cap)`
  returns the exact byte length of the resulting document, including zero.
* `lsp_utf16_edit_write(data, replacement, first_line, first_col, last_line, last_col, out, cap)`
  returns the next output offset after writing prefix, replacement and suffix.

The range is half-open, with zero-based strict UTF-16 positions, including an
empty insertion range or a range ending at the end of the document. Both
source and replacement are validated as complete UTF-8; no surrogate pair,
continuation byte or CRLF may be split. Invalid positions, reversed ranges,
invalid UTF-8, source/replacement over 65,536 bytes, cap outside 0..65,536,
result above cap, or output outside 0..1,048,576 return `-1`. Every relevant
validation, including output capacity, precedes the first byte copy.
No scratch slots are used. A successful splice may form a new CRLF or
combining sequence at a join; the result remains valid UTF-8.

This is one pure splice, not an incremental language-server implementation.
The editor still advertises full-text synchronization only. Ordered change
arrays, atomic retained-document/version commits, rangeLength compatibility
and protocol policy must be implemented and verified separately before any
incremental synchronization capability is advertised. The existing
`test-lsp-position.sh` gate also checks independently generated splice
fixtures on native and WASI.
