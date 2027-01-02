# Immutable exact GET wire agreement (offline)

Include `native/io.insi`, `native/binary.insi`, `web/views.insi`,
`web/api-get-request.insi`, `web/api-get-policy.insi`, then
`web/api-get-grant-wire.insi`. The function compares the actual supplied
immutable wire view with the exact fixed GET request permitted by supplied
policy fields:

`http_api_get_grant_wire_match(policy, grant_authority, grant_target, context, wire)`

The previous [exact GET policy matcher](api-get-policy.md) compares
abstract authority/target and context values, and the
[GET writer](api-get-request.md) constructs fixed wire bytes. This separate
check verifies the full original wire view, so caller-supplied intended
fields cannot stand in for the actual candidate bytes. No request is sent.

The same version-one 72-byte policy and 56-byte context are required.
There is no new grant or context format. First run the existing exact
policy matcher on the supplied grant authority/target using the supplied
context; this validates its descriptors, lexical field bounds, scope,
session, GET method, half-open time interval and body/request/response
limits. On success it gives the exact required wire length from the
existing canonical GET size calculation. This module never constructs
that wire in another output or input buffer.

Then require the actual wire to fit the validated policy's maximum
request wire bytes. Require its length to equal the returned exact wire
length, and compare every required segment and separator. The only
accepted bytes are, in this order:

- `GET `, exact grant target, ` HTTP/1.1`, CRLF;
- `Host: `, exact grant authority, CRLF;
- `Accept: application/json`, CRLF;
- `Connection: close`, CRLF and the final empty CRLF.

No case folding, whitespace normalization, escape decoding, query
reordering, authority rewriting, extra header, duplicate Host,
Content-Length, Transfer-Encoding, request body, trailing data or second
request is admitted. The actual wire must be a view of the complete
candidate request, not a parser-selected prefix. Outside bytes in the
original backing input do not count as part of that view; the host must
send only the exact checked view. Credentials and arbitrary headers are
not supported by this deliberately narrow contract.

### Results and priority

A positive result is the exact matching request wire length. It is not
a grant, authorization, token, receipt or transport capability.

| Result | Meaning |
| --- | --- |
| `-2` | Invalid supplied policy/context shape, fields or grant lexical syntax, inherited from the existing matcher. |
| `-3` | Existing resource refusal, or actual wire exceeds the validated policy cap. |
| `-4` | Existing exact context identity mismatch, or entire wire length/byte mismatch within the cap. |
| `-5` | Existing time refusal (outside the half-open policy interval). |

Any existing negative result is returned unchanged before inspecting the
actual wire. Only after a positive policy result does an excessive actual
wire length yield -3; all remaining unequal lengths or bytes yield -4.
For example, an expired context is -5 even when the supplied wire is too
large. This is deliberately not a general HTTP parser: unequal wire
bytes do not receive a separate syntax diagnosis.

The inherited maximum admitted authority and target lengths are 259 and
2,048 bytes, respectively; the fixed overhead is 70 bytes, so the largest
canonical request is 2,377 bytes within the 4,096-byte policy cap. All
actual wire comparisons use the returned canonical length and validated
policy field, not a separately invented length cap. Slices and CRLF pair
access check their bounds. Segment offsets are additions of bounded
field lengths; there is no user-supplied byte offset or duration
arithmetic. The algorithm is linear in the bounded fields and wire,
no allocated vectors, scratch writes, output writes or retained state.
These are layout and algorithmic properties, not measured RSS or speed.

### Host boundary

All supplied views and IDs are constructible by ordinary code; byte
agreement does not establish user approval, authenticated identity,
actual session, trustworthy time or origin. This is not remote account
access or authorization. Do not derive an allowed grant from the
untrusted wire merely to make it match. The actual trusted host must
obtain authority, target, context and limits independently from a
host-owned entitlement for the real authenticated session. It must
enforce the destination scheme, peer resolution and TLS identity,
actual immutable bytes at send time, response/deadline/cancellation
limits and revocation/replay/retry rules. A matching GET may still have
effects on a remote server. This code does not open a socket, access
tokens, authenticate a peer, store or consume any grant, or prevent a
different caller from sending unchecked bytes. No constant-time claim is
made; these compared fields must not be secrets.

### Offline verification

The existing `compiler/tests/test-websocket-upgrade.sh` adapter compiles
this module and independent literal-wire fixture driver for native and
WASI. The inert corpus uses synthetic .invalid names and conventional
integer IDs, no real targets, network, credential or session values.
It contains 90 shared-descriptor transcripts with 1,148 expected
observations: 912 distinct single-bit mutations (every bit at each of
114 wire-byte positions), every proper prefix length of that canonical
wire, actual cap/length boundaries, 13 exact positive lengths including
maximum canonical size, and inherited malformed, mismatch, time and
resource priorities. Alternative case, query/escape spelling, extra or
duplicate headers, body, trailing frame, wrapped view/nonzero offset
and overlapping alias views are covered. The alias fixture admits
overlapping borrowed views only after comparison against independent
synthetic literal grant fields; it is not a trusted derivation method.

Every observation checks scratch canaries and exact guarded output;
the module's source contains no output/scratch-writing call. Three
additional transcript-driver corruption cases require exact stderr,
exit 2 and no output. Input wire bytes/expected results are independent
inert literals, not generated by the module or the GET writer under test.
