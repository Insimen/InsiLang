# Native HTTPS document service

Run a transactional document service with [REST routing](../../stdlib/web/rest.md),
bearer authentication, conditional writes, [bounded
storage](../../stdlib/db/README.md), and optional [parallel
analytics](../compute/README.md). InsiLang implements the handler, database,
scheduler, TLS integration, and code generators. On Linux, the worker calls OpenSSL 3
for TLS and uses the system loader and libc. It does not need a managed runtime or
tracing garbage collector.

## Deployment targets

| Target | Entry | Verification for this change |
| --- | --- | --- |
| Linux x64 | Standalone TLS 1.3 listener or embedded request | Local certificate checks, persistence, concurrency and recovery |
| Linux ARM64 | Same listener and embedded request | Cross-build, bridge inspection and native CI recipe |
| Windows x64 and WASI Preview 1 | Embedded request through stdin and stdout | PE cross-build, WASI round trip |
| macOS ARM64 | Linkable command object | Cross-build |
| Android ARM64 and iOS ARM64 | Native caller-buffer library or object | Cross-build |

The embedded command expects a trusted host to terminate HTTPS, serialize
writes and durably install the returned database candidate. It is a
private application interface. Never let remote clients supply its
envelope. Physical mobile execution and public production deployments
have not been tested. A WASI command needs an embedding runtime, and
Apple device objects require the platform linker and signing.

## Build on Linux

Use Bash from the repository root, GNU coreutils, OpenSSL 3 and a
writable executable filesystem. The build verifies the current portable
seed. A server compiler builds the linker so it can accept images larger
than 65,536 bytes. The loopback address is the default shown here.

```sh
set -euo pipefail
umask 077
work=$(mktemp -d)
ln -s "$PWD"/{compiler,stdlib,examples} "$work/"
cd "$work"
case "$(uname -m)" in
  x86_64) seed=insic-linux-x64 ;;
  aarch64) seed=insic-arm64 ;;
  *) exit 1 ;;
esac
tr a-f A-F < "compiler/seeds/$seed.hex" | basenc --base16 --decode > "$seed"
grep -F "  $seed" compiler/seeds/SHA256SUMS | sha256sum --check
chmod 700 "$seed"
ic="./$seed"
if test "$seed" = insic-arm64; then
  cat compiler/core.insi compiler/targets/arm64.insi compiler/server/arm-{numeric,runtime}.insi | "$ic" > server
  cat stdlib/native/{binary,io}.insi compiler/targets/{elf-arm64,apple}.insi compiler/server/arm-{cli,host}.insi | "$ic" > host
  chmod 700 host
  printf a > arch
else
  cat compiler/core.insi compiler/targets/{x64,elf-x64}.insi compiler/server/{numeric,random,runtime,workers}.insi | "$ic" > server
  : > arch
fi
chmod 700 server
src=compiler/web/tls
cat stdlib/native/{binary,io}.insi stdlib/web/views.insi compiler/gpu/elf.insi \
  "$src"/{imports,link}.insi | ./server > link-core
if test -s arch; then
  { printf l; cat link-core; } | ./host > link
else
  mv link-core link
fi
chmod 700 link
cat "$src/platform.insi" stdlib/native/io.insi "$src"/{snapshot,worker}.insi | "$ic" > controller
cat stdlib/native/{io,utf8}.insi stdlib/web/{views,request,response,rest}.insi \
  stdlib/db/store.insi examples/service/documents.insi > app.insi
cat app.insi examples/service/worker.insi | "$ic" > doc
cat app.insi stdlib/native/binary.insi examples/service/embedded.insi | "$ic" > embedded
cat stdlib/native/io.insi stdlib/db/store.insi examples/db/init.insi | "$ic" > init
{ printf 'L18443\n'; cat doc controller; } | ./link > live
chmod 700 live init embedded
wc -c live init embedded
cat stdlib/native/io.insi stdlib/compute/{portable,ranges,events,buffer}.insi \
  examples/compute/{request,report,metrics}.insi | "$ic" > report
chmod 700 report
printf 'Build directory %s\n' "$work"
```

For a different port, relink with `L` followed by the port and LF.
Use `P` only when deliberately binding to all IPv4 interfaces. Treat
the controller and input ELF files as trusted compiler outputs. The
[linker](../../compiler/web/tls/link.insi) requires the exact runtime
layout in this revision.

## Start a private test service

Continue in the build shell. Create **new** state in an empty directory.
For deployment, provide a valid PEM certificate chain and matching
unencrypted private key, protect the key and token with filesystem
permissions and use a dedicated unprivileged service account.

```sh
run=$(mktemp -d)
cd "$run"
umask 077
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes \
    -keyout key.pem -out chain.pem -days 1 -subj '/CN=localhost' \
    -addext 'subjectAltName=DNS:localhost,IP:127.0.0.1'
openssl rand -hex 32 > token.txt
printf 'Authorization: Bearer %s\n' "$(cat token.txt)" > auth.h
"$work/init" < /dev/null > store.idb
"$work/init" < /dev/null > 23.idb
: > events.bin
"$work/live" & first=$!
"$work/live" & second=$!
trap 'kill "$first" "$second" 2>/dev/null || :' EXIT
url=https://127.0.0.1:18443
request() {
    curl --noproxy '*' --retry-connrefused --retry 2 --max-time 5 \
        --cacert chain.pem -siS -H '@auth.h' "$@"
}
request "$url/health"
request -X PUT -H 'If-None-Match: *' -H 'Content-Type: text/plain' \
    --data-binary 'draft' "$url/v1/docs/plan"
request "$url/v1/docs/plan"
request -H 'If-Match: "1"' -H 'Content-Type: text/plain' \
    --data-binary $'PUT plan reviewed\nPUT owner team-a\n' "$url/v1/docs"
request "$url/v1/docs"
request -H 'If-None-Match: "2"' "$url/v1/docs/plan"
request -X DELETE -H 'If-Match: "2"' "$url/v1/docs/plan"
request -H 'Collection-ID: 23' "$url/v1/docs"
kill "$first" "$second"
wait "$first" || :
wait "$second" || :
trap - EXIT
```

Keep the working directory private. Never reinitialize a live database
or check certificates, bearer keys or state into source control. Start
additional processes in the same directory with the same binary and
effective user ID. Linux distributes connections with SO_REUSEPORT.
Use a supervisor to restart workers. Restart to reload keys and
certificates. Stop writers before copying, replacing or restoring files.

## HTTP contract

All routes other than the liveness probe require one Authorization
header with the bearer credential. The worker loads 32–64 lowercase hex
characters with an optional final LF from `token.txt`. Use a fresh
random 64-character token. The single key grants access to all
collections. It is inappropriate for mutually untrusted tenants.

| Method and route | Operation |
| --- | --- |
| GET or HEAD `/health` | Process liveness. Does not check storage. |
| GET or HEAD `/v1/docs` | Return up to 100 sorted lines of key, revision and byte length separated by tabs. Continue with the last key in `After-Key`. A nonempty generation has an ETag. |
| GET or HEAD `/v1/docs/:key` | Read UTF-8 text. A matching If-None-Match yields 304. |
| PUT `/v1/docs/:key` | Send text/plain and a Content-Length. Create with If-None-Match `*` or replace with an exact quoted If-Match revision. |
| DELETE `/v1/docs/:key` | Remove at an exact If-Match revision. |
| POST `/v1/docs` | Change up to 128 records atomically at an exact positive collection revision. Start with PUT for an empty collection. |
| OPTIONS | Report the supported methods for either resource. |

Document keys contain 1–96 ASCII letters, digits, hyphens or underscores.
Batch lines use `PUT key text` or `DELETE key`, each with a final LF.
An absent precondition on a write yields 428, a stale revision yields
412, a conflicting batch yields 409 and an invalid batch yields 422.
Success returns the new revision as a JSON integer or a 204 for delete.
A network failure after commit can hide a successful update. Re-read
the resource before retrying. Keep snapshot backups.

The default collection is `store.idb`. Optional `Collection-ID` is a
canonical integer in 1–65,535. Provision `N.idb` explicitly with the
initializer. Unavailable or corrupt snapshots fail closed. Locks, ETags
and atomic batches are scoped to one collection. Never use a filename
from a request. Each IDB1 image is at most 256 KiB with up to 8,192
rows. The worker validates the selected snapshot for every authenticated
transaction. The separate [IDP1 server catalog](../db/README.md#larger-indexed-server-catalog)
uses a three-level index for larger files.

## Event log and operations

Create an empty private `events.bin` before startup to opt in to fixed
eight-byte metrics. Omit the file for no logging. The route index is
0 for errors or unknown routes, 1 for health, 2 for a document, 3 for
the list and 4 for a batch. The other fields are status, elapsed
milliseconds from TLS handshake completion to response preparation and
total HTTP bytes prepared. Values above 65,535 are skipped. This is
best-effort instrumentation before transmission. It records no request
text or credentials. Rotate logs externally, apply a disk quota and
analyze a stable closed segment.

```sh
{ printf '\001\005\144\000\127\002\144\000'; cat events.bin; } | "$work/report"
```

For longer segments use the [parallel file command](../compute/README.md)
with a worker budget up to 16. Each worker reads bounded blocks.

## Limits and measurements

- Each Linux process polls 64 nonblocking TLS connections. Each connection
  has a five-second handshake budget, ten seconds for one request and
  five seconds for a response. Poll checks run at 250 ms intervals or
  sooner on activity. Blocking file I/O and handler time can extend these
  deadlines. There is no dedicated request thread or per-request fork.
- Each HTTP/1.1 connection closes after one request. Headers including
  the request line fit in 8 KiB, input in 64 KiB and output in 512 KiB.
  There is no HTTP/2, HTTP/3, WebSocket or request chunking support. See
  [framing rules](../../stdlib/web/README.md). The TLS worker reserves
  slots 0–999. Custom handlers must honor this contract.
- Per-process buffer address space is 34 MiB plus code, libraries, stack
  and driver allocations. The per-connection buffers are demand paged.
  The worker discards used workspace pages with MADV_DONTNEED. OpenSSL
  manages its own native allocations. There is no garbage collector.
- Stable lock files protect read-modify-write across processes. Writers
  sync a private temporary file, rename it over the snapshot, then sync
  the directory before acknowledging success. Use a local filesystem
  with working advisory locks, atomic rename and fsync. A directory sync
  failure after rename leaves an uncertain commit. No multi-host locks
  or replication are provided. A slow disk can delay other connections
  in the same worker.
- In a Linux x64 local test, two workers handled 32 parallel fresh TLS
  connections. After 128 warmups, two batches of 1,024 health probes
  took 1.696 and 1.780 seconds including curl. Idle RSS remained 6,776
  and 6,800 KiB per process. Optional event logging was off. The test
  preceded addition of the event logger. RSS includes shared library
  mappings. Capacity depends on the deployment.

Before public deployment, evaluate application authorization, traffic
limits, monitoring, access isolation, backup restoration, availability
and load on the target systems. The [test workflow](../../.github/workflows/service.yml)
checks failures, TLS verification, concurrency and persistence.

## Embedded transaction format

Compile the same handler using `embedded.insi` instead of `worker.insi`.
Run this in the build shell from the repository root.

```sh
cat "$work/app.insi" stdlib/native/binary.insi examples/service/embedded.insi |
    "$ic" > "$work/embedded"
```

The caller passes raw HTTP, an IDB1 snapshot, the secret bytes without
LF, three little-endian unsigned 32-bit lengths in that order and the
four ASCII bytes `ISH1`. Combined input must fit the target's limit.
The default portable profile accepts 65,536 bytes in total. Use a fresh
zeroed workspace. One caller-supplied snapshot identifies the collection.
An explicit Collection-ID is rejected. Output consists of the HTTP
reply, optional replacement snapshot, the two respective little-endian
32-bit lengths and `ISR1`. Validate the entire output and durably commit
the replacement under the caller's transaction lock before sending the
reply. An empty replacement leaves the previous database intact.
