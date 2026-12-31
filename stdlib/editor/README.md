# Editor protocol framing

`lsp-frame.insi` reads the bounded base protocol used by the Language Server
Protocol (LSP). Use it as a front end for an editor transport. It does not
implement a language server, JSON-RPC dispatch, diagnostics, editor plugins,
stream I/O or a JSON parser. To verify the body as JSON, use the existing
[JSON parser](../json/README.md) separately.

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
