# HTTP response decoder

[response.insi](response.insi) extracts the body of one complete
HTTP/1.1 GET response. Use it after a trusted transport has supplied
the exact message bytes, from offset zero through byte `n - 1`. It
preserves binary content including NUL. It does not make a network
request, follow redirects, authenticate a server or execute scripts.

```insi
fn main(n)
    browser_decode(n)
```

The function returns the length of the decoded body in the output
buffer starting at byte zero. All input views continue to reference the
original HTTP message. The decoder uses four scalar slots, 6000–6003.
It resets these slots on every call and allocates no per-chunk vectors.
Only consume the output after successful completion. A failed command
returns status 2 and withholds its buffered stdout.

## Try the portable command

Run in Bash from the repository root. Set `ic` to the
[verified portable compiler](../../compiler/seeds/README.md) for Linux
x64 or ARM64. The same sources compile on the other
[portable targets](../../compiler/targets/README.md).

```sh
set -euo pipefail
work=$(mktemp -d)
cat stdlib/native/io.insi stdlib/web/views.insi stdlib/browser/response.insi \
    examples/browser/decode.insi | "$ic" > "$work/decode"
chmod 700 "$work/decode"
printf 'HTTP/1.1 200 OK\r\nContent-Length: 5\r\n\r\nhello' | "$work/decode"
printf '\n'
printf 'HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n2\r\nhe\r\n3\r\nllo\r\n0\r\n\r\n' |
    "$work/decode"
printf '\n'
```

Both messages yield `hello`. The [standalone example](../../examples/browser/decode.insi)
can also sit between a raw response source and a separate HTML parser.

## Accepted wire format

- Supply one response with at most 65,536 bytes including all headers
  and framing. The status line must start with `HTTP/1.1 200 `.
  It can occupy up to 1,024 bytes including CRLF. Status and headers
  together can occupy up to 8,192 bytes including the empty line.
- Up to 64 fields are allowed. Names use ASCII token characters.
  Values and reason phrases use printable ASCII and horizontal tabs.
  Folded headers, whitespace before the colon, bare LF and embedded
  control bytes fail validation. Comparisons of field names and coding
  tokens ignore ASCII case.
- A single decimal Content-Length must exactly match the remaining
  bytes. A single Transfer-Encoding field can instead specify chunked.
  Combining them, repeating either one or listing multiple transfer
  codings fails validation.
- A chunk size consists of 1–16 hexadecimal digits. Data can contain
  arbitrary bytes. Every size and data section ends in CRLF. A zero
  chunk must be followed by the empty line and end of input. This
  subset rejects chunk extensions and trailers.
- A response without either framing field consumes all remaining bytes
  up to the transport's confirmed end of stream. A single Connection
  field can be close or keep-alive. A keep-alive response needs explicit
  framing. For close-delimited HTTPS, the caller must verify a clean
  TLS shutdown. An interrupted read or timeout must never be passed
  as a complete response.
- Content-Encoding can be absent or a single identity value. Request
  `Accept-Encoding: identity`. Upgrades, proxy connection hints,
  partial content and responses other than 200 are unsupported.

The [checks](../../.github/workflows/browser-response.yml) cover binary
responses, 10,000 one-byte chunks, an exact 65,536-byte message, repeated
invocation, scratch isolation and malformed or ambiguous framing.
