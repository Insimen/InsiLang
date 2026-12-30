# Server-rendered handbook

Build an index, two linked detail pages, and a 404 page without JavaScript, a package
manager, or external assets. The [page writers](../../../stdlib/web/pages.md) supply
the shared document structure and escape text. The [handler](handbook.insi) holds the
content and selects the route.

## Build and run

Use Bash on Linux x86-64 or ARM64 and GNU coreutils. From the repository
root, build in a fresh directory on an executable filesystem:

```sh
set -euo pipefail
umask 077
work=$(mktemp -d)
case "$(uname -m)" in
    x86_64) seed=insic-linux-x64 ;;
    aarch64) seed=insic-arm64 ;;
    *) exit 1 ;;
esac
tr a-f A-F < "compiler/seeds/$seed.hex" | basenc --base16 --decode > "$work/$seed"
grep -F "  $seed" compiler/seeds/SHA256SUMS | (cd "$work" && sha256sum --check)
chmod 700 "$work/$seed"
ic="$work/$seed"
cat stdlib/native/{io,utf8,web}.insi stdlib/web/{views,request,response,rest,pages}.insi \
    examples/web/pages/handbook.insi | "$ic" > "$work/handbook"
chmod 700 "$work/handbook"
printf 'GET /guides/requests HTTP/1.1\r\nHost: localhost\r\n\r\n' | "$work/handbook"
```

The stdout bytes are an HTTP response, not just the body. To open the site,
use the existing [Linux loopback adapter](../README.md#serve-on-loopback).
Choose an unused port from 1024 through 65535:

```sh
cat stdlib/native/{io,binary}.insi stdlib/web/views.insi compiler/web/linux.insi \
    | "$ic" > "$work/link"
chmod 700 "$work/link"
{ printf '38571\n'; cat "$work/handbook"; } | "$work/link" > "$work/handbook-http"
chmod 700 "$work/handbook-http"
"$work/handbook-http"
```

Visit `http://127.0.0.1:38571/`. Stop the listener with Ctrl+C. GET and
HEAD are supported on all pages. OPTIONS on known pages advertises
`GET, HEAD, OPTIONS`; other recognized methods on those pages return 405.
Unknown paths and guide names return 404. Query strings do not select
templates or files. To add a guide, add a fixed index link, give its slug
an ID in `handbook_slug_id`, and choose its title and text in `handbook_show`.
This example has no accounts, database, writes or internet-facing server.

## Check the page boundary

Compile the independent [component fixture](component-check.insi):

```sh
cat stdlib/native/{io,utf8,web}.insi stdlib/web/pages.insi \
    examples/web/pages/component-check.insi | "$ic" > "$work/components"
chmod 700 "$work/components"
check() { test "$(printf '%s' "$1" | "$work/components")" = "$2"; }
check 'P/' 1
check 'P/guides/requests' 1
check 'P//example.test' 0
check 'P/guides/../other' 0
check 'P/guides/%2Fother' 0
check 'TTea & coffee <today>' '<p>Tea &amp; coffee &lt;today&gt;</p>'
if printf 'L//example.test' | "$work/components" > "$work/rejected"; then exit 1; fi
test ! -s "$work/rejected"
if printf 'Tone\0two' | "$work/components" > "$work/rejected"; then exit 1; fi
test ! -s "$work/rejected"
```

The fixture selectors are `P` (return path validity), `L` (write link), `T`
(write paragraph), `H` (write the default document shell), `B` (write the
unstyled shell), and `R` (repeat the payload in title, heading, paragraph and
link for layout checks). They read the remaining bytes unchanged. No LF is
implied.

For a local browser check, generate a long unbroken UTF-8 label:

```sh
{ printf R; for ((i=0; i<170; i++)); do printf 'éñ'; done; } | "$work/components" > "$work/reflow.html"
```

Open `reflow.html`, narrow the viewport, and press Tab. The heading,
paragraph and link should all wrap without horizontal scrolling. The linked
text stays readable with a visible keyboard-focus outline. The fixture is
not a hosted page; the live handbook above provides the matching route.

Check route behavior using the compiled pipe handler (no open port needed):

```sh
ask() { printf '%s\r\n' "$1 $2 HTTP/1.1" 'Host: localhost' "${@:3}" '' | "$work/handbook"; }
ask GET / > "$work/index"
grep -Fq "href='/guides/requests'" "$work/index"
grep -Fq "href='/guides/storage'" "$work/index"
ask GET /guides/requests > "$work/detail"
grep -Fq '<h1>Requests &amp; responses</h1>' "$work/detail"
ask HEAD /guides/requests > "$work/head"
test "$(wc -c < "$work/head")" -lt "$(wc -c < "$work/detail")"
grep -aFq 'HTTP/1.1 200 OK' "$work/head"
ask GET /guides/missing > "$work/missing"
grep -aFq 'HTTP/1.1 404 Not Found' "$work/missing"
ask OPTIONS / > "$work/options"
grep -aFq 'Allow: GET, HEAD, OPTIONS' "$work/options"
ask POST / 'Content-Length: 0' > "$work/post"
grep -aFq 'HTTP/1.1 405 Method Not Allowed' "$work/post"
```

[Render and loopback benchmarks](performance.md) describe the test
workloads, executable sizes, RSS and reproduction steps for the earlier
unstyled shell. Those measurements predate the responsive stylesheet.
