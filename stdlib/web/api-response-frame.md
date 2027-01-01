# Immutable final HTTP API response framing

Include `views.insi`, `response-frame.insi`, then
`api-response-frame.insi`. This optional pure module recognizes bounded
final HTTP/1.1 responses to ordinary API requests, including non-success
statuses. It never opens a connection, follows redirects, retries requests,
authenticates a peer, copies a body, allocates vectors or writes scratch.
The existing GET 200 fixed/EOF and chunked prefix framers are unchanged.

`http_api_response_frame(data,start,cap,eof)` returns positive metadata
for one complete wire frame, -1 for an incomplete prefix, -2 for invalid,
unsupported or truncated clean-EOF input, or -3 for a configured resource
limit. Cap is 1–65,536 wire bytes. EOF is an explicit trusted assertion,
not inferred from timeout. Bounds and the status/header grammar are checked
even before examining a payload. A valid first frame may precede unrelated
trailing bytes, which are not consumed.

For positive metadata, `http_api_frame_status(meta)` returns the exact
final status (200–599); `http_api_frame_wire(meta)`, `http_api_frame_body(meta)`
and `http_api_frame_length(meta)` return relative wire length, body offset
and body length. Invalid metadata returns -1 from each accessor. Metadata
describes the original caller-owned bytes; it is neither a file/network
capability nor a proof about any other view.

Only explicit Content-Length plus the shared strict header grammar is
supported for ordinary final responses. 204 has no body and refuses
any Content-Length; 304 has no body and an optional Content-Length describes
a representation, not a wire body; 205 requires explicit zero length.
No body is read for these three statuses. A 304 representation length
still obeys the shared bounded decimal header validation. Remaining
200–599 statuses require exactly one explicit nonnegative length.
Transfer-Encoding, nonidentity encoding, ambiguous length and unsupported
fields retain the base parser's refusal contract. The status line is
bounded to 1,024 bytes, all headers to 8,192 bytes and 64 fields.
Reason phrases may be empty but require the separator space.

This is not a complete HTTP client. Informational 1xx responses,
HEAD and CONNECT semantics, tunnels, protocol upgrades, close-delimited
or chunked bodies, redirect resolution, content decoding, JSON/media-type
validation, TLS and network authority are outside this API.
The caller must obtain bytes through a separately authorized transport
and independently decide how to interpret them. No credentials or
external destination are involved in the fixtures.

The inert corpus exercises status classes, partial prefixes, confirmed
truncation, explicit and no-content response rules, invalid status/header
grammar, duplicate length, relative offsets, resource boundaries and
a full-size raw input. The existing release test adapter replays the
InsiLang drivers with exact output/status and scratch guards on its native
and WASI targets.
