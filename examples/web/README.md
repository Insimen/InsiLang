# Build a small HTTP API

Start with the [text route](hello.insi), then try the [API example](api.insi) for a
health check, bounded integer addition, a UTF-8 name, and JSON echo. Both programs run
without a listening socket. See the [HTTP library](../../stdlib/web/README.md) for
request framing and available response writers.

For a website that renders HTML instead of JSON, start with the
[multipage handbook](pages/README.md). For a read-only browser directory and JSON API sharing the same records, try the [Insimen service directory](insimen/README.md).

## Build on Linux x64 or Linux ARM64

Start in the repository root with Bash and GNU coreutils. Verify the
matching portable compiler, then select the application modules.

```sh
set -euo pipefail
work=$(mktemp -d "$PWD/.web.XXXXXXXX")
case "$(uname -m)" in
    x86_64) seed=insic-linux-x64 ;;
    aarch64) seed=insic-arm64 ;;
    *) exit 1 ;;
esac
tr a-f A-F < "compiler/seeds/$seed.hex" | basenc --base16 --decode > "$work/$seed"
grep -F "  $seed" compiler/seeds/SHA256SUMS | (cd "$work" && sha256sum --check)
ic="$work/$seed"
chmod 700 "$ic"
cat stdlib/native/io.insi stdlib/web/{views,request,response}.insi \
    examples/web/hello.insi stdlib/web/app.insi | "$ic" > "$work/hello"
cat stdlib/native/{io,utf8,web}.insi stdlib/web/{views,request,response,query}.insi \
    examples/web/api.insi stdlib/web/app.insi | "$ic" > "$work/api"
chmod 700 "$work/hello" "$work/api"
printf 'GET / HTTP/1.1\r\nHost: localhost\r\n\r\n' | "$work/hello"
printf '\n'
printf 'GET /sum?a=13&b=29 HTTP/1.1\r\nHost: localhost\r\n\r\n' | "$work/api"
printf '\n'
```

The two commands return HTTP 200 with bodies `Hello, InsiLang!` and
`{"sum":42}`. To make a new application, copy `hello.insi`, edit
`route`, then use that path in the first build command. The same
source files work with the other [portable compilers](../../compiler/targets/README.md).
The library is independent of the host's socket API.

## Serve on loopback

Continue in the same shell. The [InsiLang linker](../../compiler/web/linux.insi)
accepts an unprivileged port on one line followed by a trusted portable
Linux executable. Choose a free port from 1024 through 65535. The
result is a standalone ELF command with no dynamic loader or shared
library imports. The listener always binds to IPv4 loopback.

```sh
cat stdlib/native/{io,binary}.insi stdlib/web/views.insi compiler/web/linux.insi |
    "$ic" > "$work/link"
chmod 700 "$work/link"
{ printf '38451\n'; cat "$work/api"; } | "$work/link" > "$work/serve"
chmod 700 "$work/serve"
"$work/serve"
```

From a second terminal, try the following commands.

```sh
curl --noproxy '*' -i 'http://127.0.0.1:38451/health'
curl --noproxy '*' -i 'http://127.0.0.1:38451/sum?a=13&b=29'
curl --noproxy '*' -i 'http://127.0.0.1:38451/name?name=Insi+%26+friends'
curl --noproxy '*' -i --data-binary 'hello' 'http://127.0.0.1:38451/echo'
```

| Request | Body |
| --- | --- |
| GET /health | `ok` |
| GET /sum?a=13&b=29 | `{"sum":42}` |
| GET /name?name=Insi+%26+friends | `{"name":"Insi & friends"}` |
| POST /echo with payload `hello` | `"hello"` |

Each operand in the sum must be a decimal from 0 to 1,000,000,000.
The name must be nonempty after decoding. HEAD sends headers only.
Stop the server with Ctrl+C.

## Parallel workers

Prefix the port with `+` to enable Linux `SO_REUSEPORT`. Start as many
independent copies as you want to serve simultaneous clients, subject to
available system resources. Linux distributes new connections among
listeners with the same effective user ID. Each worker has its own
bounded memory and can be stopped independently. There is no per-request
process creation, shared application state or garbage collector.

```sh
{ printf '+38454\n'; cat "$work/api"; } | "$work/link" > "$work/worker"
chmod 700 "$work/worker"
(
    "$work/worker" & first=$!
    "$work/worker" & second=$!
    trap 'kill "$first" "$second" 2>/dev/null || :' EXIT
    curl --noproxy '*' --retry 2 --retry-connrefused --parallel --parallel-max 8 \
        -fsS --max-time 5 'http://127.0.0.1:38454/sum?a=[1-3000]&b=7' > "$work/replies"
    seq 8 3007 | sed 's/.*/{"sum":&}/' | LC_ALL=C sort > "$work/expected"
    sed 's/}/}\n/g' "$work/replies" | LC_ALL=C sort | cmp - "$work/expected"
)
```

Use an ordinary decimal port for exclusive binding. A shared port allows
other processes under your own user ID to receive some requests. A slow
client can still delay subsequent connections assigned to its worker.

## Scope of the listener

Use it to develop and test local endpoints. It accepts one request per
connection and processes one connection per worker at a time. It has no TLS, access
control, WebSocket upgrade, keep-alive, or chunked transfer support.
It scans incoming bytes for the end of the header. If the POST payload
has not arrived in full, the parser reports the required byte count and
the adapter waits for the rest before dispatch. It enforces three-second
socket timeouts and checks a coarse monotonic read budget between reads.
Partial clients may be disconnected without an HTTP response.

A checked handler failure produces an empty 500 response and resets the
request workspace. Startup or socket setup failures cause status 2.
Link only trusted executables built by the matching portable compiler.
The linker checks the expected executable layout but cannot validate
arbitrary code. Keep local endpoints free of secrets and privileged
side effects. Loopback clients can include other local applications.

## Measurements

A Linux x86-64 Cloud test used the portable seed in this repository and
curl 8.14.1. The plain command was 12,165 bytes, the API command was
19,745 bytes and the linked API listener was 20,707 bytes. The ARM64
API and listener cross-builds were 27,604 and 28,460 bytes.

After [removing unused functions](../../compiler/tools/README.md) the
Linux x64 API was 18,672 bytes. Its standalone listener used 19,627
bytes on disk, or 19,671 bytes with shared-port support. In an earlier
test, the trimmed listener's idle RSS was 44 KiB after a warmup and
successive batches of 1, 1,000 and 10,000 sums. Two shared-port workers
served 3,000 checked sums with eight parallel connections. The two
idle RSS readings after the run were 44 KiB and 40 KiB.

The earlier three batches of 5,000 sequential requests completed in 0.71, 0.94
and 1.09 seconds on the same Linux x86-64 process. The test compared
all 15,000 results against the expected sums. Idle process RSS was
40 KiB after warmup and each batch. The command reserved 2,236 KiB
of virtual address space including its stack mapping. A separate
65,536-byte request reported a 128 KiB RSS high-water mark. These
figures exclude the client and kernel socket memory. Timing includes
the client and connection setup. They are local observations and will
depend on the machine and workload.

With the same server running, the following commands reproduce a batch
from a second Bash terminal. Use a fresh directory for the output.

```sh
out=$(mktemp -d)
time curl --noproxy '*' -sSf -w '\n' --max-time 3 \
    'http://127.0.0.1:38451/sum?a=[0-4999]&b=7' > "$out/replies"
seq 7 5006 | sed 's/.*/{"sum":&}/' | cmp - "$out/replies"
```

The [native web workflow](../../.github/workflows/web.yml) includes
tests for both Linux architectures. It covers malformed requests,
split reads, the 64 KiB boundary, exact output lengths, escaping and
recovery from a checked failure.

[Fieldwork gear library](gear-library/README.md) is a separate application
using the same directory renderer under its own routes, plus a server-rendered
equipment pricing form and JSON API. It needs neither JavaScript nor an
Insimen account.
