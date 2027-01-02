# Exact final GET response admission (offline)

Include `native/io.insi`, `native/binary.insi`, `web/views.insi`,
`web/api-get-request.insi`, `web/api-get-policy.insi`,
`web/api-get-grant-wire.insi`, `web/response-frame.insi`,
`web/api-response-frame.insi` and `web/api-get-response-admission.insi`.

`http_api_get_response_admit(policy, grant_authority, grant_target, context, request, completion, response)`

This optional immutable comparison composes the existing
[exact GET wire agreement](api-get-grant-wire.md) and
[final API response framer](api-response-frame.md). The original framer
allows a complete frame before unrelated trailing bytes. This module
instead admits exactly one final response occupying the entire supplied
wire view, within the prior exact GET's requested response wire cap.
It deliberately requires a confirmed clean transport end for the fixed
`Connection: close` exchange; a short read, timeout, canceled operation
or incomplete connection is never equivalent to that end. It reads no
socket, obtains no host facts, and provides no authorization.

Use the original immutable version-one policy and context, exact grant
authority and target, and exact complete request view. The first check
is the existing request matcher. The context's supplied time is the
observed send tick, not the response completion tick. The requested
response cap (1..65,536 wire bytes) is already bounded by policy; both
the entire received view and the existing frame limits must fit it.

The new **completion observation** is exactly 56 bytes: seven signed
big-endian i64 fields in order.

| Field | Validation |
| --- | --- |
| schema | 1 |
| scope id | Positive and exactly equal to original context |
| session id | Positive and exactly equal to original context |
| method | 1 (GET only) |
| observed end tick | Nonnegative, at or after send tick, strictly before policy expiry |
| received wire count | Nonnegative and exactly equal to the entire supplied response view length |
| terminal disposition | 1 confirmed clean end, 2 timeout, 3 canceled, 4 I/O/TLS failure, 5 still open |

Only disposition 1 permits frame admission. For the other known
dispositions, the observation tick is the time the host observed the
failure or unfinished state. Unsupported dispositions, schemas and
methods are invalid. All times must use the same trusted host epoch and
unit; the comparisons use no signed subtraction, addition or duration
conversion. This optional response admission contract is intentionally
stricter than validating a request at send time: its observed completion
must also be within the grant's half-open lifetime.

### Results and refusal order

Positive is the existing final API frame metadata, describing only
the exact original response view. Use the existing
`http_api_frame_status`, `http_api_frame_wire`, `http_api_frame_body`
and `http_api_frame_length` accessors. A positive result can describe
2xx, 3xx, 4xx or 5xx data; it is not a success status or permission
to interpret the body, redirect, retry or make another request.

| Result | Meaning |
| --- | --- |
| -2 | Inherited malformed request policy/context or lexical syntax |
| -3 | Inherited request/resource refusal |
| -4 | Inherited identity or actual request-wire mismatch |
| -5 | Inherited request time refusal |
| -6 | Malformed completion descriptor |
| -7 | Completion scope/session or exact received-count mismatch |
| -8 | Completion tick before observed send tick or at/after policy expiry |
| -9 | Recognized non-clean or unfinished terminal disposition |
| -10 | Entire response view exceeds validated requested cap, or framer resource refusal |
| -11 | Invalid, unsupported or truncated final framing |
| -12 | A positive prefix frame does not occupy the entire supplied response view |

The order is the inherited request result, completion shape, identity
and exact received count, observed completion time, confirmed clean end,
actual entire-view cap, then the existing final parser and exact frame
length. The existing parser's -3 becomes -10, any other nonpositive
framing result becomes -11. The complete frame check runs only after
the earlier checks pass. For example, a valid but expired completion
returns -8 even if its response is oversized. An in-cap malformed
frame remains -11, not a trailing-byte diagnosis.

Only the previously supported explicit-length, identity-encoding final
API responses and 204/205/304 no-body cases are admitted. The shared
header grammar, status-line limit 1,024, header limit 8,192, count
limit 64 and wire limit 65,536 remain unchanged. Unknown headers and
status semantics are not new application permissions. No 1xx, protocol
upgrade, transfer coding, compressed or close-delimited payload is
supported, even with a clean end. Bytes outside the originally
supplied response view are ignored; the host must independently supply
the whole actual receive view, rather than select a favorable prefix.

The module reuses both validators without copying either wire,
allocating a vector, writing scratch/output or retaining any state.
It adds only bounded scalar comparisons and uses the same bounded
framing work. These are algorithmic/layout claims, not measured
physical RSS or throughput.

### Host boundary

Every descriptor, identity label, time, disposition and buffer here is
constructible by ordinary code. None proves a real grant, peer,
authorization, session, trusted clock, cancellation or clean end.
The shared identities do not uniquely identify an individual request:
a trusted host must independently bind this exact request and response
to the same actual live operation, not derive facts from reply bytes.
These values are not capabilities, authenticated receipts, secrets or
replay protection. A matching request may have remote effects.

A separately authorized transport must independently hold the actual
host-owned entitlement, authenticated session, exact destination scheme,
peer resolution and TLS identity, immutable bytes at send time and
actual trusted completion observations. It must enforce byte limits
during reads (not after allocating an unbounded response), deadline,
revocation, races, cancellation, redirects/retries and replay rules,
and must interpret TLS shutdown and other I/O outcomes correctly.
For this contract it must supply cleanly completed bytes or refuse,
never substitute a claimed EOF for timeout or missing data. It must
discard the exchange rather than reuse a connection under this narrow
close contract. A fabricated descriptor, selected response prefix,
or same-scope response from another operation cannot stand in for those
facts. There is no socket, credential access, host transport, grant
issuance/consumption or real account access in this module.

### Offline verification

The existing `compiler/tests/test-websocket-upgrade.sh` adapter appends
native and WASI replay of independent synthetic literal descriptor and
wire fixtures. Expected positive frame metadata and its accessors
are calculated from literal status/known header/body lengths, not
from the InsiLang validators. Test-only full-size responses place
independently specified descriptors inside an arbitrary binary body
to exercise overlapping immutable views at the actual 65,536-byte
entry limit. The independent literal descriptors are checked by the
driver; this is never a method for trusting a real reply. All examples
use synthetic .invalid authorities, numeric labels and offline bytes.

The corpus contains 419 expected observations in 57 transcripts;
53 positive metadata results and 366 refusal results. It covers
every proper prefix of one literal response (41), 120 distinct
single-bit framing mutations and 24 arbitrary payload mutations
(which remain admissible; this is not an integrity check), 14 trailing
frame/body cases, strict grammar, all completion domains, signed
maximum-tick deadlines, exact cap and header boundaries, and inherited
request errors including 15 representative request single-bit
mutations. The earlier full request mutation corpus remains unchanged.
Two full-size input views test the requested cap of 65,535 (refused)
and 65,536 (exact positive). Each observation checks scratch canaries
and exact guarded output, including all metadata accessors. Four
separate malformed driver inputs require exit 2, exact diagnostic and
empty output.
