# WebSocket accept-key generation

Include `stdlib/web/websocket-handshake.insi` for the **Sec-WebSocket-Accept** value required by [RFC 6455 §4.2.2](https://www.rfc-editor.org/rfc/rfc6455.html#section-4.2.2).

- `ws_accept_key_valid(key: [byte])` returns 1 only for the canonical standard Base64 encoding of exactly 16 bytes. It rejects incorrect length, padding, nonzero pad bits, whitespace, invalid alphabet bytes, and the URL-safe variant.
- `ws_accept_key(key: [byte], out, scratch)` writes the 28 ASCII bytes of the accept value into the output buffer at `out` and returns `out + 28`. It returns −1 on invalid key or bounds **without writing to output or scalar scratch**.

The caller supplies 26 exclusive, consecutive scalar scratch slots. `scratch` must be in 0..65510 inclusive and `out` in 0..1048548 inclusive. Scratch is overwritten on success (including the digest and rolling schedule). Keep it separate from application state. No heap or vector allocation, I/O, socket, TLS or external cryptographic dependency is used. The SHA-1 computation is restricted to the validated key text plus fixed protocol GUID and two padded blocks. SHA-1 is obsolete for security purposes; this routine exists only for WebSocket's mandatory protocol challenge, not passwords, authentication, signatures, collision resistance or other hashing use.

HTTP callers must pass exactly the parsed field value after stripping only permitted header whitespace, enforce uniqueness and validate the full HTTP Upgrade request before sending any response. The helper does not parse headers, enforce an origin or host policy, choose subprotocols or extensions, perform the opening handshake, or manage a connection. Do not treat its result as authorization.

The protocol example:

| Input | Accept |
| --- | --- |
| `dGhlIHNhbXBsZSBub25jZQ==` | `s3pPLMBiTxaQ9kYGzzhZRbK+xOo=` |

Local verification: `bash compiler/tests/test-websocket-handshake.sh /path/to/native-compiler`, or `bash compiler/tests/test-websocket-handshake.sh /path/to/wasi-run /path/to/insic.wasm`. The fixed guard fixture checks invalid scratch/output bounds, untouched adjacent storage and malformed-key refusal. If Python 3 is available, an independent standard-library oracle tests canonical/random keys, every last input byte, malformed padding and alphabet bytes, and exact SHA-1/Base64 output.
