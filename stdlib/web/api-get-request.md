# Bounded immutable API GET request construction

Include `native/io.insi`, `web/views.insi`, then
`web/api-get-request.insi`. The optional module constructs exactly one
HTTP/1.1 GET request from caller-supplied immutable authority and
origin-form target bytes. It has no transport, credential, cookie,
arbitrary header, method selector, request body, URI resolution or
redirect/retry behavior. The nominally read-only method is not proof
that an arbitrary remote server would have no effects. Only synthetic
offline inputs are tested here.

The fixed wire order is GET target HTTP/1.1, Host, Accept: application/json,
Connection: close, then the empty terminating line. Every delimiter is
CRLF; no Content-Length or body is emitted. Authority and target bytes
are preserved without normalization.

- The authority is at most 259 bytes: ASCII host name up to 253 bytes,
  nonempty dot-separated labels of 1–63 ASCII letters, digits or internal
  hyphens, no trailing dot. Optional colon and one to five decimal port
  digits, 1–65,535, no leading zero. No scheme, user information, bracketed
  IPv6, whitespace or Unicode. Numeric-looking labels are only syntax,
  not an assertion of valid IP addressing, resolution or destination.
- The origin-form target is 1–2,048 bytes, begins with one slash,
  rejects network-path form `//`, raw fragments and backslashes, space,
  controls, non-ASCII and characters outside the admitted RFC-style
  path/query set. Percent escapes must be two hex digits; encoded C0
  controls, DEL and backslash are refused. Escapes are preserved, not
  decoded; escaped space and UTF-8 bytes can be supplied. The module does
  not canonicalize path segments or interpret query syntax. Lexical
  admission is never an authorization decision.
- The caller supplies a wire cap 1–4,096 bytes. Input field maximum
  overage or insufficient output/wire capacity returns -3. Invalid cap,
  output index or syntax within the field bounds returns -2. The size
  query checks field bounds and all lexical syntax before considering
  the requested wire cap. Every write bounds/argument check precedes
  the first output byte.

| Function | Result |
| --- | --- |
| `http_api_get_size(authority,target,cap)` | Positive exact wire length, or -2/-3; no output or scratch writes. |
| `http_api_write_get(authority,target,index,cap)` | Next output index, or -2/-3 with no output mutation. Uses caller output range within 0..1,048,576. |

Successful writing never alters input or scratch, writes only the final
chosen interval, and retains no state or vector allocations. Input
validation scans at most 259 authority and 2,048 target bytes; the output
is bounded by the wire cap and buffer limit. No implicit I/O is performed.

## Response metadata boundary

A separately authorized host transport must enforce the exact operation,
destination, resource, cancellation and deadline grant before sending any
bytes. This module is not such a grant. It cannot connect to any host.

For an obtained immutable response, the optional
[API final response framer](api-response-frame.md) supplies status, wire
span, body offset and body length for the *same original validated view*.
Handle incomplete, truncated/invalid and limit results distinctly.
An Accept header is a preference, not evidence of JSON or an authenticated
peer. Apply independently validated response-header/media-type semantics
and JSON validation before interpreting a body. Generic immutable response
header lookup is a separate future building block; no claim of transport,
automatic retries, content decoding, HEAD semantics, or full HTTP client
support is made here.

## Offline fixtures and round trip

The test adapter replays inert authority/target bytes and exact expected
wire or refusal using the pure InsiLang driver. Valid round-trip cases also
feed the emitted bytes to the existing HTTP request parser with no network.
The fixture corpus includes maximum input/cap, last output-byte boundary,
strict injection/port/label/escape refusal, scratch and adjacent output
guards, and explicit refusal with seeded output. It never performs a real
request, resolves a host, supplies a credential or accesses a service.
