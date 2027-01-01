# Immutable exact GET policy matching (offline)

Include `native/io.insi`, `native/binary.insi`, `web/views.insi`,
`web/api-get-request.insi`, and `web/api-get-policy.insi`. The new
function compares immutable, bounded values, without I/O, allocation,
scratch or output mutation:

`http_api_get_policy_match(policy, grant_authority, grant_target, context, authority, target)`

The authority and target of both sides obey the exact lexical GET builder
contract. Match is byte-for-byte (including authority case, explicit port,
percent-escape spelling and query order); there is no path prefix,
normalization, wildcard, DNS, URI resolution or redirect. This strict
equality may refuse semantically equivalent spellings intentionally.

The version-one **policy descriptor** is exactly 72 bytes, nine signed
big-endian i64 fields in order:

| Field | Validation |
| --- | --- |
| schema | 1 |
| scope id | positive, exact host-defined service/operation identity |
| session id | positive, exact host-defined session identity |
| method | 1, GET only |
| not-before | nonnegative host-defined time tick |
| expiry | strictly greater than not-before |
| max request wire bytes | 1..4096 |
| max response wire bytes | 1..65536 |
| max request body bytes | exactly zero |

The **operation context** is exactly 56 bytes, seven signed big-endian
i64 fields: schema (1), scope id (>0), session id (>0), method (1),
current host time tick (>=0), actual body byte count (>=0), bounded
requested response wire cap (1..65536). Scope and session must match
exactly. The current tick is accepted in the half-open interval
[not-before, expiry). No time arithmetic, clock, or unit conversion is
performed. Both time values must be bound to the same trusted host epoch
and unit. GET body count must be zero; actual request wire length and
requested response cap must not exceed the policy's maxima.

Positive output is *only the exact matching request wire length*, not an
authorization, token or transport handle. Negative statuses:
-2 malformed descriptor or lexical GET syntax, -3 resource limit,
-4 exact identity/authority/target mismatch, -5 time outside interval.
Malformed descriptor shape/fields come first, then both lexical inputs
(malformed before size), then exact match, then time and resource limits.
No field can be omitted; unsupported schema versions or methods refuse.

## Host trust boundary

All these values are constructible by an ordinary program. A matching
result proves only equality and bound checks on the supplied bytes. It
does NOT prove that a user approved an operation, that the policy came
from a trusted issuer, that the session is real, that the clock is
trusted, or that a remote server will perform a read-only action.
Never trust caller-supplied policy, time, scope/session IDs or claimed
payload size in place of host-owned facts. IDs are labels, not secrets.

A future host transport must independently retrieve a host-owned grant,
verify real authenticated session and operation entitlement, actual
destination scheme/peer resolution/TLS identity, exact request bytes,
body length, and actual resource/deadline/cancellation limits immediately
before sending, and enforce response bounds while reading. It must also
handle revocation/races and prevent redirect/retry from reusing a grant.
No grant persistence, credentials, token signing, secret access,
network action, external service, or implicit authentication is
provided by this module. No caller may treat these numeric descriptors
as a capability. The module does not change the existing GET writer or
other service APIs.

Offline fixtures use synthetic .invalid names, conventional scalar IDs
and exact guarded outputs; no network, credentials, real accounts or live
targets are involved.
