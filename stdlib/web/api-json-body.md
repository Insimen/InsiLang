# Bounded JSON response body admission

This optional composition accepts **offline bytes already supplied to the
program**. Include `native/io.insi`, `native/utf8.insi`,
`native/utf8_text.insi`, `json/parse.insi`, optionally `json/query.insi`,
then `web/views.insi`, `web/response-frame.insi`,
`web/api-response-frame.insi`, `web/api-response-header.insi`,
`web/api-json-media.insi` and `web/api-json-body.insi`.

`http_api_json_parse(input_count,start,cap,eof,base,slots)` uses the original
entry input buffer, not a caller-supplied byte view or packed metadata.
Pass the actual input count supplied by `main(n)` (or a deliberately
shorter, verified prefix). As with the existing input and JSON APIs,
claiming more than the available input is a caller error that can trap
at `bytes`; the function cannot discover the real entry count from a
fabricated integer. `start` is an absolute offset in that prefix. The
function independently admits one complete final response, consults its
unique Content-Type under the same narrow media rules, then parses only
the exact framed nonempty body. Bytes preceding the response or following
the frame are not interpreted as JSON.

| Result | Meaning |
| --- | --- |
| positive | Live JSON root handle in caller-owned slots; null is a positive handle, not missing. |
| -1 | Incomplete response. |
| -2 | Invalid framing/arguments, unsupported coding or truncated response. |
| -3 | Framing resource limit. |
| -4 | Duplicate Content-Type. |
| -5 | Outside the supported narrow JSON media label subset. |
| -6 | Content-Type absent. |
| -7 | Admitted frame has no body. |
| -8 | Invalid caller scratch reservation. |
| -9 | The existing JSON parser refused syntax, encoding or its caller scratch capacity. |

The order is argument/frame admission, unique media admission, nonempty
body, then scratch preflight and JSON parsing. Bodyless 204, 205 and 304
frames never invoke the parser; earlier media/field errors still take
precedence. Other final statuses, including 4xx/5xx error responses, can
contain JSON. Parsing is not a success-status check, MIME generalization,
trust, authorization, authenticated identity, body schema check or
transport. The existing identity-only, explicit-length frame limits stay
unchanged; chunked or compressed responses are refused.

Reserve an exclusive scratch interval of `slots` words starting at
`base`, inside 0–65535, with at least four words. It must be disjoint from
all other live caller reservations/documents. This is the existing parser's
caller-owned scratch contract; the wrapper cannot discover unrelated
reservations. Scratch validity is checked without signed overflow. Frame,
media, empty-body or scratch-preflight refusals do not modify any scratch.
Once parsing starts (a positive result or -9), all old handles in the
reserved interval are invalidated; its contents may change even on
failure. No outside words or output are modified. Use `json_kind`,
`json_key`, `json_at`, `json_raw` and other existing query APIs only on
live success handles. The wrapper does not copy input, allocate vectors,
write output or make I/O calls. The JSON parser is the existing bounded
caller-scratch implementation, not a second grammar or a new allocator.

The offline synthetic reference cases exercise exact byte spans and
queryable handles, all distinct refusal codes, raw input boundaries,
bodyless and error statuses, malformed UTF-8/JSON, duplicate keys,
scratch capacity and caller guards. The driver compares every scalar
scratch word before/after (outside the admitted parse range, or all
words on earlier refusal). No real account, credential, remote request
or server is used.
