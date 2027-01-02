# One-shot exact GET exchange ledger (host-owned, offline)

Include the existing GET response admission module and its documented
dependencies, then `api-get-exchange.insi`. This module is a serial
caller-owned lifecycle helper, not a transport, grant issuer, network
capability, credential store, sandbox or authentication proof.

Reserve 536 consecutive scalar scratch words (4,288 logical bytes).
A header of eight words tracks marker, state, exact positive scope/session,
last consumed grant ID (high-water), request width, terminal result and
reserved zero. The remaining 528 words store the exact policy (72 bytes),
context (56 bytes), and full canonical request (up to 4,096 bytes), packed
eight bytes per signed word. A partial word packs at most seven bytes.
There is no heap, hash collision, or response copy.

- `http_api_exchange_words(0)` returns 536. `http_api_exchange_init(base,scope,session)`
  initializes a fresh zero-marker, bounded region and binds the positive
  trusted host labels; returns 1 or -20. Do not overlap any other live
  scratch regions or reinitialize a live ledger.
- `http_api_exchange_claim(base,id,policy,authority,target,context,wire)`
  admits one active exchange. ID must be strictly greater than the last
  consumed positive ID; there is no arithmetic increment or wrap. Existing
  exact wire agreement must succeed, then scope/session must equal the
  ledger. On success return exact request length, record the entire
  validated policy/context/wire, mark ID consumed and active. Nothing is sent.
  Every refusal leaves the ledger unchanged.
- `http_api_exchange_complete(base,policy,authority,target,context,wire,delivery,response)`
  attempts final completion. Delivery is exactly 64 bytes: signed i64 BE
  grant ID followed by the existing 56-byte completion observation.
  Fewer than eight bytes means unreadable ID and no mutation. A readable
  ID unequal to the exact active ID (or no active exchange) changes nothing.
  A matching readable ID permits **one terminal attempt**: invalid delivery
  width, changed snapshot, or any response-admission refusal closes the
  exchange just as success does. Policy, context and full request must
  byte-match the stored snapshot, then the existing exact GET admission
  checks authority, target, completion and response view. Return the prior
  admission result or ledger refusal. Clear all copied words; retain
  high-water and terminal result. No polling or retry, including when the
  disposition is still open; the host must wait until its terminal event.
- `http_api_exchange_cancel(base,id)` accepts only the exact active ID,
  clears the copy and records revoked state/result -26, returns 1.
  Wrong/stale ID does not alter the active exchange. Revoking before claim,
  authenticating host events and terminating a real transport are host duties.
- `http_api_exchange_state(base)` returns 0 fresh, 1 active, 2 terminal,
  3 revoked. `http_api_exchange_highwater(base)` returns latest consumed
  ID, zero initially. `http_api_exchange_result(base)` returns zero fresh
  or active, terminal result otherwise. Invalid ledger returns -20.

Codes: -20 invalid ledger or initialization; -21 another active exchange;
-22 invalid/stale ID or no matching active exchange; -23 ledger identity
mismatch; -24 changed stored snapshot; -25 unreadable/malformed delivery;
-26 recorded revocation. Original request and response checks retain their
-2 through -12 codes and ordering whenever reached. Positive claim length
or positive completion metadata is not permission, success status or proof
of authentication. Existing APIs are unchanged.

The immutable inputs and scratch belong to a trusted serial host; no
raw writes, overlapping regions, concurrent operations, or ledger reset
while in use. IDs are monotonic per ledger/session, not globally unique;
no restart persistence or protection from dishonest callers that can
forge host fields, replace or reset state. Grant issuance, user/session
authorization, actual peer/TLS identity, DNS and destination policy,
trusted timestamps/deadlines, revocation and exact raw transport remain
outside this helper. A future host must use the exact approved wire and
record the entire actual response, and must actively terminate canceled
or expired transport. No automatic redirects/retries, credentials or
production connections are introduced. Existing Linux browser HTTPS
fetch is not this adapter: it chooses and decodes browser GETs, not the
exact canonical service wire/whole-response contract.

Independent executable tests replay 1886 observations across 16 inert
synthetic transcripts, plus both existing full-size 65,536-byte raw
response fixtures. Existing maximum lexical authority/target lengths
(259/2,048) constrain canonical wire below the 4,096 allocation ceiling;
4,096 and 4,097 actual mismatched wire bytes refuse. Cover initialization,
end-of-scratch, isolated canaries, all canonical short-wire byte
mutations, exact copied word checks, each tail width, changed descriptor
or request, signed maximum ID, stale/wrong ID, cancellation, malformed
and unfinished matching terminal, and clearing all retained payload.

Consumption/clearing semantics describe normal program returns only.
An abnormal runtime abort, process termination or power loss is not
an atomic or durable transition. If a host cannot establish that the
operation completed normally, it must fail closed and revoke/discard
the external grant and transport; it must never retry or reissue the
same ID because of apparent local state. Restart/persistence remains
the trusted host's responsibility.
