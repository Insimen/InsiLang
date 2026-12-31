# WebSocket opening request validation

This module validates a deliberately strict, single-message HTTP/1.1 WebSocket opening request using [RFC 6455 §4.2](https://www.rfc-editor.org/rfc/rfc6455.html#section-4.2) and HTTP field syntax. It does not open a connection, authenticate any user or write an HTTP response.

Concatenate `stdlib/native/io.insi`, `stdlib/web/views.insi`, `stdlib/web/request.insi`, `stdlib/web/websocket-handshake.insi`, then `stdlib/web/websocket-upgrade.insi` and an application's entry point. The existing regular HTTP parser continues to reject Upgrade requests.

- `ws_upgrade_validate(n,target,host,origin,protocol,scratch)`: validates the complete input and policy, returns the positive byte offset of the 24-byte key, or −1. Reserve 66 exclusive consecutive scalar slots, starting at 0..65454.
- `ws_upgrade_accept(n,target,host,origin,protocol,out,scratch)`: validates first, then writes only the 28 ASCII bytes of the accept value, returns `out+28` or −1. Reserve 92 exclusive consecutive scalar slots starting at 0..65428, and ensure `out` is 0..1048548. No output is modified on rejection. The first 66 slots hold parser metadata; the last 26 hold the fixed SHA-1 protocol calculation. These slots may be changed on failure. HTTP request-line helpers also reserve 65520..65535; do not overlap either reservation with application state.

The caller chooses all policy values:

- `target` is the exact expected origin-form request target, **including any query**, compared byte-for-byte without decoding.
- `host` is the exact approved ASCII authority, compared case-insensitively. DNS-style names and IPv4-shaped names with an optional numeric port (1–65535) are supported; IPv6 literals, userinfo, non-ASCII authority, empty labels and malformed labels are rejected.
- `origin` is either the exact allowed serialized `http://` or `https://` origin (required if nonempty) or an empty string (Origin must be absent). This is an explicit policy, not authentication. In particular, do not accept missing Origin from a browser-only endpoint, and do not construct the policy from the untrusted Origin header.
- `protocol` is the exact supported subprotocol token (must appear in the client's offer list if nonempty) or empty (the protocol header must be absent). It is case-sensitive. The caller must include the selected protocol in the HTTP 101 response if configured.

The complete request uses exact CRLF delimiters, GET, HTTP/1.1, one Host, one Connection with an Upgrade token and no close token, one Upgrade containing only websocket (case-insensitive), version 13, and one canonical Base64 key of 16 bytes. Empty/malformed/duplicate list tokens and duplicate header fields (including all unknown fields) are rejected. Unknown fields otherwise use printable ASCII and horizontal tabs. Header names use the HTTP token alphabet. Header count is at most 64, request size at most 8192 bytes, target length at most 2048, parsed token lists at most 16 entries. Content-Length may be absent or a single decimal zero; Transfer-Encoding, Expect, extensions and a client-sent Sec-WebSocket-Accept are rejected. No body, pipelining, extra frame bytes, obsolete folding, HTTP/2 or HTTP/3. This is a strict policy subset: it intentionally rejects several HTTP forms that more general implementations may support, including multiple Upgrade protocols, repeated fields and blank list elements.

No heap/vector allocation or external crypto/network dependency is used. No socket, TLS, proxy trust, user/session authorization, cross-origin authentication, replay defense or full WebSocket session management is provided. An actual server must independently authenticate/authorize before issuing 101 and transfer connection ownership only after successfully sending the full response. If transport buffers contain frames following the request, preserve them outside this validator. Do not treat a valid accept value or Origin/header policy as authorization.

Local verification: `bash compiler/tests/test-websocket-upgrade.sh /path/to/native-compiler` or `bash compiler/tests/test-websocket-upgrade.sh /path/to/wasi-run /path/to/insic.wasm`.
