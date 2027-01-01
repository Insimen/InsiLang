# Immutable final API response field lookup

Include `native/io.insi`, `web/views.insi`, `web/response-frame.insi`,
`web/api-response-frame.insi`, and `web/api-response-header.insi`.
`http_api_header_lookup(data,start,cap,eof,name)` returns one uniquely
named field from the same original, **complete** final response view.
The query is a 1–256 byte ASCII field token, compared case-insensitively.
An empty or non-token name returns −2; a longer name returns −3. Query
validation precedes frame admission.

The module itself revalidates the complete immutable final response using
the unchanged API frame parser. A caller cannot supply forged frame
metadata. Frame statuses −1 (incomplete), −2 (invalid/unsupported/truncated)
and −3 (bounded limit) propagate unchanged. Even when the headers are
available, an incomplete explicit body does not expose a field value.
All existing final-response restrictions, including status/header/body
framing and content-encoding admission, remain in force.

A valid frame yields:

- Positive bounded metadata for one matching field, including an empty
  value. Decode with `http_api_header_value_offset(meta)` (relative to
  the supplied response origin) and `http_api_header_value_length(meta)`.
- 0 if the name is absent.
- −4 for multiple matching fields, including different ASCII casing,
  identical values or empty duplicate values. There is no concatenation,
  comma splitting or first/last preference. Framing-invalid duplicate
  fields still return the base parser's −2.

The span excludes leading/trailing SP and HTAB, preserving all internal
bytes and casing. Accessors return −1 for nonpositive/out-of-bound span
metadata. A structurally admissible scalar span is not proof about any
bytes or a capability. Use only the actual positive result on the same
unchanged original view; do not use unrelated or fabricated span values.
Offsets and lengths are bounded by the 8,192-byte header limit, scanned
at most twice (the complete parser, then single bounded header scan);
the 64-field parser cap is retained. Body bytes and trailing frames are
never searched. No output, scratch, vector, or payload-copy mutation.

This just identifies immutable header bytes; it does not interpret
Content-Type, JSON, cache, authorization, authentication, cookies, TLS,
redirects, or any other header semantics. It neither accesses a service
nor grants permission to transmit bytes. Any host transport must enforce
its independent trusted authorization and destination/time/resource rules.

The test adapter uses synthetic in-memory frames and inert expected bytes,
including exact offset/trim/empty/duplicate behavior, complete-body
requirements, signed bounds, suffix exclusion, frame refusal, header/field
caps and forged accessor metadata; no actual network, accounts or secrets.

The local adapter replays 189 independent fixtures, including 108
complete-prefix/explicit-EOF observations and ten span accessor boundary
cases. The driver checks scratch canaries and a preserved output prefix.
