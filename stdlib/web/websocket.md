# Bounded WebSocket framing

Include `stdlib/native/utf8.insi` followed by
`stdlib/web/websocket.insi`. The codec accepts RFC 6455 frames in
immutable byte views and does not allocate a decoded payload, use scalar
scratch storage, or perform I/O. It is a framing/validation library, not
a WebSocket server, HTTP Upgrade handshake, TLS implementation, socket
scheduler, or extension-negotiation implementation. RSV bits are rejected.

## Structural frame parser

`ws_frame(data, start, cap, masked)` parses one frame beginning at the
specified offset in the byte view. The payload cap must be 0 through
65,536, and the expected wire-mask flag must be 0 (server-to-client) or
1 (client-to-server). Start may be at the end of the view. Return values:

| Result | Meaning |
| --- | --- |
| >0 | Complete, structurally valid frame metadata. |
| -1 | Incomplete header, key, or payload. |
| -2 | Invalid caller argument or malformed frame. |
| -3 | Canonical declared payload length exceeds the configured cap. |

Invalid caller arguments are checked first. If fewer than two header
bytes are available the result is incomplete; otherwise the base header
is checked for reserved bits, unknown opcodes, expected role, and control
FIN/length constraints before reading extended lengths. Partial extended
lengths return incomplete. Nonminimal extended lengths and a set most
significant bit in the 64-bit length are invalid. A close frame with a
one-byte payload is invalid. A valid declared length exceeding the cap
returns -3 even if the full payload or mask key is not yet available.
The parser never constructs an overflowing unsigned 64-bit wire length.

Positive metadata encodes

```
payload_length * 1024 + header_bytes * 64 + opcode * 4 + FIN * 2 + mask
```

Use `ws_length`, `ws_header`, `ws_opcode`, `ws_fin` and
`ws_masked` to extract fields from positive metadata. Advance by header
plus payload length to parse another frame. `ws_payload_byte(data, start,
meta, index)` validates the supplied metadata against the same immutable
view, checks the payload index, and applies the rotating key for masked
frames. An invalid index or fabricated metadata terminates with a checked
failure instead of reading an unchecked byte. The view's native input
limit also applies; a canonical declared length at the cap does not imply
that a too-large frame can be admitted into a portable input view.

## Message and close validation

Optionally call `ws_message(data, start, meta, state, cap)` after each
complete frame. Start with state 0 and pass forward only a successful
returned state from the same message stream. The cap here is the
aggregate data-message payload limit (0..65,536 bytes); control frames
do not count against it. This is separate from the frame-size cap.

The helper returns the next nonnegative state (0 when idle), -2 for an
invalid frame, state, sequence or UTF-8 payload, and -3 for a data
message exceeding its aggregate cap. A positive state encodes
`total_bytes * 32 + mode * 8 + UTF8_tag`, where mode 1 is text and mode
2 is binary. The UTF-8 tag is 0..7, as defined by the native UTF-8
library; binary messages use tag 0. The state is caller-owned, and
cannot authenticate previous frames supplied by an untrusted caller.

An initial text/binary frame cannot interrupt an unfinished data
message, and a continuation requires an active fragment. Text UTF-8
validation carries a continuation tag across fragments, rejects invalid
or truncated sequences on FIN, and scans bounded blocks of at most
256 bytes without assembling or copying the message. Binary payloads
are not UTF-8 validated. Ping and pong leave the fragmented state
unchanged. Close frames leave it unchanged but validate an empty
payload or a permitted two-byte status followed by a valid UTF-8
reason. The permitted statuses are 1000–1003, 1007–1014 and 3000–4999;
other reserved codes are rejected. Application-specific handling of a
received close and the closing handshake remain the caller's
responsibility.

These helpers do not authenticate peers, produce masking keys, send
frames, manage network buffers, or enforce transport-level deadlines.
The caller retains incomplete input, applies connection/message quotas,
handles protocol failures and closure, and owns the connection state.
