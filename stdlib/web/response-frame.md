# Immutable HTTP response prefix framing

`response-frame.insi` provides a bounded, read-only framing query for an
HTTP/1.1 GET 200 response. It is useful when a caller receives a partial
prefix and must distinguish missing bytes from an invalid response before
passing an exact complete message to a transport or decoder. It does not
perform a network request, allocate a response buffer, decode transfer
coding, copy a body, authenticate a peer, or implement TLS or HTTP/2/3.
The existing complete browser decoder and request parser are unchanged.

Include `stdlib/web/views.insi` before this module. The caller supplies an
immutable byte view and a starting offset within it. No scalar scratch,
output writes or vector allocations are used by framing or metadata queries.

## API

`http_response_frame(data, start, cap, eof)` returns:

- Positive packed metadata for one complete frame.
- −1 when more input is needed (or a clean EOF has not yet been reported).
  A partial line's final grammar cannot always be decided until CRLF.
- −2 for invalid arguments, malformed or unsupported syntax, or truncation
  when `eof` is 1.
- −3 for a configured wire/header/status/field limit or Content-Length
  exceeding the bounded capacity.

`cap` is the maximum wire length of one frame, 1–65,536 bytes. `eof` is
an explicit caller assertion: 0 for a prefix that may grow, 1 only for a
confirmed clean transport end of stream. It is not inferred from a short
read or timeout. The module does not verify transport closure. A fixed
Content-Length frame may finish before the supplied view ends; trailing
bytes are not consumed and the returned wire span locates the boundary.
A close-delimited frame consumes all available bytes from `start` only
when a clean EOF is asserted. If the prefix exactly fills its configured
cap and the only missing fact is clean EOF, the result remains incomplete.

The metadata accessors validate the packed shape and return −1 on invalid
metadata. `http_frame_wire(meta)` is the complete wire byte count relative
to `start`; `http_frame_body(meta)` is the relative body offset;
`http_frame_length(meta)` is the payload length; `http_frame_mode(meta)` is
1 for explicit Content-Length, 3 for clean EOF. Metadata is descriptive,
not a capability or authorization to read an arbitrary view. A caller
must keep using the original validated bytes and its own checked bounds.

## Deliberate protocol subset

- The status line must start exactly with `HTTP/1.1 200 ` and use printable
  ASCII or horizontal tabs in the reason. The line including CRLF is at
  most 1,024 bytes. Status and headers together, including the empty line,
  are at most 8,192 bytes and 64 fields.
- Header names use ASCII token characters; field values use printable
  ASCII or horizontal tabs. CRLF is required. Bare LF or other controls
  are invalid, including in a partial line. Names and defined coding
  comparisons are ASCII case-insensitive. Optional spaces/tabs around
  parsed field values are trimmed.
- At most one Content-Length field is accepted, even if repeated values
  would be identical. Its value must be 1–19 decimal digits, with a
  nonnegative length at most 65,536. Zero and leading zeros are accepted.
  Transfer-Encoding, including chunked, is unsupported by this first
  prefix framer and returns −2; a future separate chunk scanner can
  extend support without altering this contract.
- Content-Encoding is absent or one identity value. Connection is absent
  or one close/keep-alive value. Keep-alive requires explicit length.
  Trailer, Upgrade, Proxy-Connection and Content-Range are unsupported,
  as in the existing complete browser decoder. Other valid fields are
  ignored. No payload semantics are inferred from its bytes.

All offsets are relative to the immutable view. Header scans stop at the
configured bounds; no read advances beyond available bytes. Each completed
header advances the cursor; recursion is bounded by 64 fields. Decimal
conversion checks capacity before multiplication and never constructs an
out-of-range signed length. Packed metadata fits within 50 bits. No existing
HTTP parser, runtime or compiler ABI is modified.

## Offline verification

The independent inert fixture file `compiler/tests/response-frame-fixtures.cases`
contains 965 observations across 151 transcripts, including every prefix of
representative fixed/empty/close/concatenated/offset frames and two raw
maximum-size cases. Each row holds index, mode D or R, observation count,
base64 input and base64 exact expected stdout. Compile the D driver by
concatenating `stdlib/native/{io,binary}.insi`, `stdlib/web/{views,response-frame}.insi`
and `compiler/tests/response-frame-driver.insi`. Compile the R driver with
`stdlib/native/io.insi`, the same two web modules and
`compiler/tests/response-frame-raw.insi`. The guard uses the same R prelude
and `compiler/tests/response-frame-guards.insi`; supply exactly
`HTTP/1.1 200 OK\r\nContent-Length: 3\r\n\r\nabcnext` with real CRLF.
Successful guard output is exactly `A`. Every replay requires status zero,
no stderr and exact stdout. No live network, outside server or transport is
used. Fixture SHA-256:
`3150d9d13222421d1bb553f8d9b2afd9c7a6ea6b0228b48f36cfb129ca28abc6`.
