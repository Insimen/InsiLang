# Browser components for InsiLang

Fetch and inspect HTTPS documents without running their code. The components handle
navigation, message framing, document indexes, selectors, and links. They do not
include a graphical browser, CSS layout, JavaScript, cookies, tab isolation, or a
sandbox. Treat documents and link destinations as untrusted.

| Component | Scope |
| --- | --- |
| [HTTPS client](../../compiler/web/tls/fetch.insi) | Linux x64 and ARM64 ELF, verified server identity, HTTP/1.1 GET |
| [HTTP response decoder](../../stdlib/browser/response.md) | Content-Length, chunked and connection-close bodies |
| [HTTPS URL processing](../../stdlib/browser/url.insi) | Authority validation, relative navigation, dot segments and same-origin comparison |
| [HTML tree](../../stdlib/browser/html.md) | UTF-8 inspection, text extraction, attributes, links and bounded selector queries |

The decoder, URL processor and document tools are portable across all
seven compiler targets. The standalone HTTPS connector needs the Linux
loader, libc and OpenSSL 3. Windows, macOS, Android, iOS and WASI
applications can supply a response or document through a host interface.

## Build a document inspector

Run in Bash at the repository root with a [verified portable compiler](../../compiler/seeds/README.md)
at `$ic`. Use a new directory for the commands.

```sh
set -euo pipefail
out=$(mktemp -d)
cat stdlib/native/{io,utf8}.insi stdlib/web/views.insi \
    stdlib/browser/{html,tree}.insi > "$out/tree.insi"
cat "$out/tree.insi" examples/browser/inspect.insi | "$ic" > "$out/inspect"
cat "$out/tree.insi" stdlib/browser/select.insi examples/browser/query.insi |
    "$ic" > "$out/query"
cat "$out/tree.insi" stdlib/browser/url.insi examples/browser/links.insi |
    "$ic" > "$out/links"
cat stdlib/native/io.insi stdlib/web/views.insi stdlib/browser/url.insi \
    examples/browser/resolve.insi | "$ic" > "$out/resolve"
cat stdlib/native/io.insi stdlib/web/views.insi stdlib/browser/response.insi \
    examples/browser/decode.insi | "$ic" > "$out/decode"
chmod 700 "$out"/{inspect,query,links,resolve,decode}
printf '%s' '<title>Docs</title><article><a href="../api">Read API</a></article>' > "$out/doc"
"$out/inspect" < "$out/doc"
{ printf 'article > a\n'; cat "$out/doc"; } | "$out/query"
{ printf 'https://example.org/en/index\n'; cat "$out/doc"; } | "$out/links"
printf 'https://example.org/en/index\n../api' | "$out/resolve"
```

The selector returns `Read API`. The link manifest emits `S`, a tab and
`https://example.org/api`. E marks external origins. The resolver prints
the normalized destination and then 1 for the same origin or 0 for
another origin. The resolver reads a base URL, LF and a reference.
Omit the trailing newline. It rejects invalid references with status 2.

## Fetch over HTTPS

Follow the [Linux service build](../service/README.md#build-on-linux)
through the build step. Stay in that directory with the same shell
variables. Only the builder and compiler are required to generate the
client. The executable reads one URL and writes just the response body.

```sh
cat "$src/platform.insi" stdlib/native/io.insi stdlib/web/views.insi \
    stdlib/browser/url.insi "$src/fetch.insi" stdlib/browser/response.insi |
    "$ic" > client
{ printf C; cat client; } | ./link > fetch
chmod 700 fetch
```

Use an HTTPS origin that you trust. For a local test with the temporary
certificate from the [service guide](../service/README.md#start-a-private-test-service),
build a separate client and give it the test CA. Run these commands
while the server is up.

```sh
cd "$work"
{ printf T; cat client; } | ./link > fetch-local
chmod 700 fetch-local
cd "$run"
cp chain.pem ca.pem
printf 'https://localhost:18443/health' | "$work/fetch-local"
```

The C build uses OpenSSL's system trust paths. T replaces the trust store
with the local `ca.pem` for testing. Both verify the chain and DNS or
IPv4 identity. A missing issuer or invalid certificate fails the request.
The client uses TLS 1.2 or newer and SNI for DNS hosts. It asks for
identity encoding, accepts one complete 200 response up to 65,536 bytes
including framing and requires a clean TLS shutdown. DNS resolution is
synchronous. Connection and transfer share a 15-second deadline after
resolution. There is no redirect handling, decompression, authentication
or automatic following of links. Never expose it as an unrestricted
server-side URL fetcher. Apply destination policy separately.

## Navigation contract

- The URL module accepts printable ASCII HTTPS URLs up to 2,048 bytes,
  DNS-style names or IPv4 literals, and optional decimal ports. No
  credentials, IPv6 literals, whitespace, malformed percent escapes,
  other schemes, IDNA conversion or URL guessing. It lowercases host
  names, removes port 443 and handles literal and percent-encoded dot
  segments. A fragment never enters the request target.
- `url_https(start,count)` parses an absolute URL into scratch.
  `url_target(pos,0)` writes the request target into the output.
  `url_resolve(pos,base,count,start,length)` writes a normalized URL
  and returns the end offset or zero on failure. Offsets address the
  current input. Use `url_same_origin(0)` only after success.
- The link tool accepts a caller-supplied document URL plus LF and HTML.
  It considers at most 192 literal links and omits raw ampersands to
  avoid confusing character references with literal destinations.
  It does not apply HTML base elements. Inspect decoded attributes
  separately when needed. Never treat a same-origin result as permission
  to transmit data.
- The URL module uses slots 600–619 and 1000–5097. The response decoder
  uses 6000–6003. The tree uses 8192–65535. Allocate a fresh workspace
  for each document. See the [HTML limits](../../stdlib/browser/html.md).
