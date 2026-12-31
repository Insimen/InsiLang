# Run a native InsiLang database

Use the [portable tool](kv.insi) for a small key-value snapshot or the [server
catalog](catalog.insi) for indexed file access. Both use the same [transaction and
storage library](../../stdlib/db/README.md). Run the steps below in Bash from the
repository root on Linux x64. Choose a fresh private temporary directory on an
executable filesystem.

## Portable snapshots

```sh
set -euo pipefail
umask 077
work=$(mktemp -d)
ic="$work/insic-linux-x64"
tr a-f A-F < compiler/seeds/insic-linux-x64.hex | basenc --base16 --decode > "$ic"
grep '  insic-linux-x64$' compiler/seeds/SHA256SUMS | (cd "$work" && sha256sum --check)
chmod 700 "$ic"
cat stdlib/native/io.insi stdlib/db/store.insi examples/db/init.insi |
    "$ic" > "$work/init"
cat stdlib/native/io.insi stdlib/web/views.insi stdlib/db/{store,import}.insi \
    examples/db/{edit,kv}.insi | "$ic" > "$work/kv"
chmod 700 "$work/init" "$work/kv"
"$work/init" </dev/null > "$work/empty.idb"
{
    printf 'edit 0\nput 0 region/eu 5\nParis\nput 0 region/us 6\nAustin\nend\n'
    cat "$work/empty.idb"
} | "$work/kv" > "$work/regions.idb"
{ printf 'list region/\n'; cat "$work/regions.idb"; } | "$work/kv"
{
    printf 'edit 1\nput 1 region/eu 4\nOslo\ndel 1 region/us\nend\n'
    cat "$work/regions.idb"
} | "$work/kv" > "$work/next.idb"
{ printf 'get region/eu\n'; cat "$work/next.idb"; } | "$work/kv"
printf '\n'
{ printf 'check\n'; cat "$work/next.idb"; } | "$work/kv"
```

The listing reports two rows at revision 1. The second edit replaces
one value and removes the other. The lookup returns `Oslo`. The final
line `2 1 64` means generation 2, one row and a 64-byte file.

The command accepts one request followed by the complete input image.
Only `init` omits the image. The dedicated `init` executable takes no
input. The portable command's input limit is 65,536 bytes **including
the request**. Use the host interface for larger snapshots or compile
the same sources with a [server profile](../../compiler/server/README.md).
A missing key or rejected transaction exits with status 2. Never store
a failed program's output or redirect directly over its input file.

| Request, with LF after each line | Result |
| --- | --- |
| `init` | Empty IDB1 image |
| `check` | Generation, row count and image byte length |
| `get KEY` | Raw value without a trailing newline |
| `list` or `list PREFIX` | Rows in sorted order. Each contains version, value size, key size and the raw key separated by spaces, then LF. |
| `edit BASE`, changes, `end` | Complete candidate image, only when the generation and all key versions match |

A change is either `del VERSION KEY` followed by LF or
`put VERSION KEY LENGTH` followed by LF, exactly LENGTH payload bytes
and a final LF. Zero is create-only. Use positive key versions for
replacement and deletion. Use nonempty keys without spaces or LF in
the command protocol. The library supports arbitrary binary keys.

## Larger indexed server catalog

Continue in the same shell. This builds a Linux x64 server compiler.
For ARM64 see the [native database workflow](../../.github/workflows/database.yml).
The [Windows profile](../../compiler/server/windows.md) uses named
`model.ilm` and `output.ilm` files for FD 3 and FD 4. Use a separate
private directory for database tools to avoid confusing models and
catalogs. The shared runtime's filenames do not change the data format.

```sh
bash compiler/server/build-cross linux-x64 "$ic" > "$work/server"
chmod 700 "$work/server"
cat stdlib/native/io.insi stdlib/web/views.insi \
    stdlib/db/{store,catalog,compact}.insi examples/db/{edit,catalog}.insi |
    "$work/server" > "$work/catalog"
chmod 700 "$work/catalog"
catalog="$work/catalog"
data="$work/orders.idp"
printf 'init\n' | "$catalog" > "$data"
printf 'edit 0\nput 0 order42:state 4\npaid\nput 0 order42:item 3\npen\nend\n' |
    "$catalog" 3<"$data" > "$work/segment"
cat "$work/segment" >> "$data"
printf 'list order42:\n' | "$catalog" 3<"$data"
printf 'get order42:item\n' | "$catalog" 3<"$data"
printf '\n'
printf 'check\n' | "$catalog" 3<"$data"
```

These instructions assume a **single writer in a private test directory**.
The command reads a stable file on FD 3. An edit checks the global
revision, routes keys to one shard, applies a conditional transaction
and writes only the append segment to stdout. Never apply a segment more
than once. On a real server, serialize preparation and publication under
one stable lock. A plain append can be interrupted. Use durable append
with a separately synchronized known-good length or publish a verified
copy by synchronized atomic replacement. See the
[host agreement](../../stdlib/db/README.md#host-agreement).

The text after `edit` is the global catalog revision. Per-key versions
come from `list` and may differ from this revision. Use a distinct prefix
such as `order42:` per transaction group. `list PREFIX:` returns one
namespace. `head` reads only the last commit record. `check` traverses
every reachable directory and shard before returning the same status
fields. Both print global revision, total live rows and file length.

### Compaction and recovery

Here a second commit updates a row. A cut-off copy of its segment models
a failed write. The known-good length is captured before appending.

```sh
good=$(wc -c < "$data")
printf 'edit 1\nput 1 order42:state 7\nshipped\nend\n' |
    "$catalog" 3<"$data" > "$work/segment2"
{ cat "$data"; head -c 20 "$work/segment2"; } > "$work/interrupted.idp"
printf 'restore %d\n' "$good" |
    "$catalog" 3<"$work/interrupted.idp" 4>"$work/restored.idp"
printf 'get order42:state\n' | "$catalog" 3<"$work/restored.idp"
printf '\n'
cat "$work/segment2" >> "$data"
printf 'compact\n' | "$catalog" 3<"$data" 4>"$work/compact.idp"
printf 'check\n' | "$catalog" 3<"$work/compact.idp"
printf 'get order42:state\n' | "$catalog" 3<"$work/compact.idp"
printf '\n'
```

The recovered value is `paid`. The compacted value is `shipped`.
Opening an append also checks the previous commit record and exact
revision. A complete delta attached to an equal-length but
wrong-revision base is rejected. This complements, not replaces, the
stable writer lock and independently recorded known-good boundary.
A direct synthetic restart test is available as
`bash compiler/tests/test-db-lineage.sh "$catalog"`.
`compact` and `restore` require a separate, empty output file on FD 4.
They stream a replacement and print its length. Discard partial output
on any error. Never open the current catalog on FD 4. Restore only from
a recorded, valid boundary. Recovery does not salvage a damaged database
without a known intact revision.

## Local measurements

The Linux x64 builds of `init`, `kv` and `catalog` occupied 15,785,
22,854 and 33,560 bytes. The portable state tests and a key lookup also
ran under WasmEdge. The WASI `kv` file occupied 12,584 bytes. The server
catalog was cross-compiled to Linux ARM64, Windows x64, macOS ARM64,
Android ARM64 and iOS ARM64. These builds require their platform file
adapter or application integration. No physical phone tests were run.

One Linux x64 experiment appended 24,576 keys named `account00000:profile`
through `account24575:profile`, each with a 49,152-byte value. The file
used 1,250,230,336 bytes before compaction and 1,211,925,632 bytes after.
A full check passed on each file. Point lookups matched the source bytes.
Samples of `/proc/PID/smaps_rollup` taken 0.5 seconds into verification
and compaction showed process RSS of 108 KiB and 168 KiB, respectively.
Peak RSS was not measured. These samples exclude kernel
file cache, the shell and concurrent processes. This test used one local
writer without durable synchronization. It does not establish serving
throughput or crash tolerance under production load.
