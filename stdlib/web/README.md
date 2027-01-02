# HTTP applications in InsiLang

Use [REST](rest.md) for typed resources, conditional writes, and authorization. It
shares the HTTP framing and bounded buffers described here. The separate
[immutable response prefix framer](response-frame.md) distinguishes incomplete,
invalid and complete fixed-length or clean-EOF HTTP responses without copying
or modifying input, output or scalar workspace. The optional [API final response
framer](api-response-frame.md) recognizes final success and error statuses
with bounded explicit-length and no-content response rules. The separate [bounded API GET
request writer](api-get-request.md) serializes immutable caller-supplied
request bytes without transport or credentials. An optional [exact GET policy
matcher](api-get-policy.md) compares supplied immutable bounds and context;
the optional [exact wire agreement check](api-get-grant-wire.md) additionally
compares the complete supplied GET wire with those fields. Neither is
transport authorization or a grant issuer. The optional [exact final GET
response admission](api-get-response-admission.md) binds whole supplied
response bytes to that request's bounded context and completion
observation, with no claim of authenticated transport. The optional
[one-shot GET exchange ledger](api-get-exchange.md) records a host-owned
serial claim/completion lifecycle without performing transport. The [HTTPS
example](../../examples/service/README.md) combines those helpers with a persistent
transactional document store.

[Build a working API](../../examples/web/README.md) with InsiLang and run it
over a pipe, through an embedded caller, or on a Linux loopback socket.
A program defines one route function. The library handles request parsing,
response framing, bounds and the program entry.

```insi
fn route(method, body: [byte])
    if http_path_is("/") * (method != 3)
        http_text(200, "Hello, InsiLang!")
    else
        http_problem(404)
```

Use the [current modular compiler](../../compiler/seeds/README.md)
with the following files in order. Append your
route and [app.insi](app.insi) once. You can also put the route after
`app.insi` to reuse a concatenated prelude across several programs.

| Task | Files |
| --- | --- |
| Plain text and HTTP | `stdlib/native/io.insi`, `stdlib/web/{views,request,response}.insi` |
| JSON and HTML escaping, URL query values | Add `stdlib/native/{utf8,web}.insi` before `stdlib/web/query.insi` |
| Entry and handler | Your route, then `stdlib/web/app.insi` |

All handlers run with ordinary byte views. Scalar slots 65520 through
65535 are reserved for HTTP state. Keep the response inside the output
buffer and return its length. Avoid a second `main`. The network adapter
is an optional build step on [Linux x64 and ARM64](../../compiler/web/linux.insi).
The [parallel worker mode](../../examples/web/README.md#parallel-workers)
distributes connections across several processes on a single local port.
A portable command reads one complete raw request on stdin and writes a
complete HTTP response on stdout. An embedding can provide the same bytes
through the target's buffer interface with fresh, zeroed workspace.

## Server-rendered pages

Use [page components](pages.md) for escaped text, validated local links and
an HTML document shell. The [handbook example](../../examples/web/pages/README.md)
serves linked index and detail pages with GET, HEAD and OPTIONS.

## Reusable byte operations

[views.insi](views.insi) also works by itself in command-line tools.
There is no HTTP dependency. Delimiter searches use the
[modular compiler's checked scanner](../../compiler/native.md#modular-language).
On x64 and ARM64 it skips groups of four 16-byte vectors, then checks
matching blocks in order. WASI uses 64-bit words. Short tails stay
inside the view. The operations allocate no vectors and do not modify
scratch slots. See the [HTTP measurements](../../compiler/benchmarks/bulk/README.md)
and [parser compatibility tests](../../compiler/tests/http-corpus.md).

| Call | Result |
| --- | --- |
| `text_is(a, b)` | 1 for byte-for-byte equality, 0 otherwise |
| `ascii_equal(a, b)` | Same comparison with ASCII case folding |
| `view_find(data, start, end, byte)` | First matching index in [start,end), or end. Invalid ranges fail. |
| `decimal_up_to(data, maximum)` | An unsigned decimal within the limit, or −1 for invalid, empty or out-of-range input. Accepts up to 19 digits including leading zeros. |

## Requests and routes

`route(method, body)` receives 1 for GET, 2 for HEAD and 3 for POST.
`body` is a view of the original input. Use `http_path_is("/sum")`
for exact path matching. It excludes the query and preserves encoded
characters. Avoid using request paths directly as filesystem paths.

[request.insi](request.insi) expects a single HTTP/1.1 request with CRLF
line endings, an origin-form target beginning with `/` and one Host field.
Field names compare without regard to ASCII case. The host subset accepts
ASCII letters, digits, periods and hyphens with an optional decimal port
in 1–65535. The local network adapter requires `localhost` or `127.0.0.1`.
This check only restricts the authority. It does not authenticate a user.

- The entire request fits in 65,536 bytes. The request line and header
  section together, including the final blank line, fit in 8,192 bytes.
  The target fits in 2,048 bytes. Up to 64 header fields are accepted.
- POST needs exactly one Content-Length and that many payload bytes.
  GET and HEAD accept absent or zero length. Transfer-Encoding, Expect,
  Upgrade, folded fields, duplicate Host or Content-Length, and additional
  bytes in the same message are rejected.
- Header values use printable ASCII and horizontal tabs. Targets use
  visible ASCII and exclude fragments and backslashes. Percent-encode
  non-ASCII query values. The body can contain arbitrary bytes. Check
  `utf8_valid(body)` before passing untrusted data to a UTF-8 writer.
- The example route makes each application-level method decision
  explicitly. Unsupported methods receive 405. Unknown routes receive 404.
  HEAD uses the same representation as GET and suppresses the body.

## Query values

[query.insi](query.insi) scans at most 64 ampersand-separated fields per
lookup. Names are case-sensitive literal bytes. An equals sign separates
a name from its value. Only the first equals sign splits a field.

| Call | Behavior |
| --- | --- |
| `query_location(name)` | Positive opaque location for one matching field, 0 if missing, −1 if ambiguous or over the field limit |
| `query_value(name)` | Raw encoded value view. Missing, ambiguous and empty values all yield an empty view. |
| `query_number(name, maximum)` | Parse one raw decimal field using `decimal_up_to`. No percent decoding for numeric fields. |
| `query_valid(data)` | Check percent escapes and the decoded UTF-8, rejecting NUL |
| `write_query_json(index, data)` | Decode the value directly into a quoted JSON string in the output buffer |
| `write_query_html(index, data)` | Decode into escaped HTML element text |

The two writers decode `+` to space and `%HH` to a byte exactly once.
They fail on malformed input. Use `query_valid` for a recoverable 400
response. As with the [native escaping functions](../native/web.md),
use HTML escaping for text inside an element only. Keep JSON separate
from inline script and markup.

## Responses

Use `http_text(status, text)` for a fixed text response or
`http_problem(status)` to use the standard reason as the text. For
generated content, first call `http_begin(status, kind)` to obtain the
initial output index, then pass the final index to `http_finish(end)`.
The kinds are 0 for UTF-8 plain text, 1 for JSON and 2 for UTF-8 HTML.
Supported statuses are 200, 400, 404, 405, 411, 413, 414, 417, 431 and 500.

```insi
fn sum_response(a, b)
    let index = http_begin(200, 1)
    http_finish(write_int(index, a + b))
```

The body is written once. The library fills a reserved seven-byte
Content-Length field and pads unused positions with spaces. It emits
`Connection: close`, `Cache-Control: no-store` and `X-Content-Type-Options: nosniff`.
Fixed header strings keep user data out of the header block.
A response including headers must fit within 1 MiB. These helpers do
not validate JSON syntax or the contents of caller-provided text.

## Data lifetime

No tracing collector, managed runtime or request heap is required. Header
and field lookups borrow the original input. Scalar slots, vectors and
response bytes have a fixed capacity. Do not retain views across calls.
The linked Linux commands reset the stack, call budget and vector cursor
for each invocation. Between connections they discard scratch, vector
and output pages with `madvise(MADV_DONTNEED)`. Requests larger than
4 KiB also trigger input page reclamation. Small inputs reuse a bounded
input area. This is a memory reuse policy. It offers no secure erasure
guarantee. See the [runtime limits](../../compiler/native.md) and
[measured example](../../examples/web/README.md#measurements).

## WebSocket framing

For established WebSocket streams, the [bounded frame codec](websocket.md)
validates masking, frame lengths, fragmentation and UTF-8 without assembling
message buffers. It does not implement the HTTP upgrade or transport.

The optional [chunked prefix framer](response-chunked-frame.md) extends the
immutable response framing API with strict bounded chunked coding and keeps
the original fixed/clean EOF API unchanged.

For complete final API responses, the optional [immutable unique header
lookup](api-response-header.md) revalidates the original response and
returns a bounded value span without copying a body or interpreting
header semantics. It adds no transport or authority.
The optional [JSON media label classifier](api-json-media.md) recognizes a
strict application/json subset on the same admitted response, not JSON
validity, body presence or authority.
The optional [JSON response body admission](api-json-body.md) composes
the exact admitted frame/media and existing caller-scratch JSON parser
over the original input-buffer body span. It returns a live JSON handle
only for a complete, nonempty, supported JSON body, not proof of trust,
permission, schema, success status or transport.
