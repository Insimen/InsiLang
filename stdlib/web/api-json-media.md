# Immutable JSON media label classification

Include `native/io.insi`, `web/views.insi`, `web/response-frame.insi`,
`web/api-response-frame.insi`, `web/api-response-header.insi`, and
`web/api-json-media.insi` in that order.
`http_api_json_media(data,start,cap,eof)` reuses complete-frame unique
header admission; it does not accept caller-supplied parsed metadata.

| Result | Meaning |
| --- | --- |
| 1 | A unique `application/json` Content-Type without parameters. |
| 2 | The same media label with exactly one `charset=utf-8` or `charset="utf-8"` parameter. |
| 0 | No Content-Type in the admitted frame. |
| -1 | Incomplete frame. |
| -2 | Invalid, unsupported or truncated frame. |
| -3 | Framing resource limit. |
| -4 | Multiple matching Content-Type fields. |
| -5 | The unique field value is outside this deliberately narrow supported subset. |

ASCII case folds media and charset spelling. The existing header lookup
trims outer SP and HTAB; SP/HTAB around the optional single semicolon
is also accepted. No whitespace around `=` or quoted escapes, other
parameters, structured-suffix media labels, comma lists or other charsets
are admitted. Result -5 deliberately makes no distinction between other
valid media labels and malformed media labels; this is not a general MIME
parser. Duplicate field detection precedes value classification.

This only identifies the label attached to the same complete validated
response bytes, not body presence, successful status, valid UTF-8, valid
JSON, identity, trust, permission or an authenticated server. A 204 or
304 response may describe a media label without a body. Check the exact
status and body span independently and apply appropriate bounded text and
JSON validation. The scanner visits only the bounded header value (at
most 8,192 bytes) after existing header and field caps. It copies nothing,
allocates no vectors, modifies no output or scratch and does no I/O.
Synthetic offline fixtures cover ordinary media labels, parameters,
case and whitespace, missing/duplicate fields, complete-frame prefixes,
explicit EOF, signed origin/cap/eof checks, and length/field limits.
