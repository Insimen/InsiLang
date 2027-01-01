# Transactional key-value storage in InsiLang

Run a [storage command](../../examples/db/README.md) or build on the functions below.
Both profiles use ordered byte keys, conditional edits, and one revision per
successful transaction. They share explicit bounds, scalar folds, and caller-owned
buffers. Reads do not allocate one vector per query or start a garbage collector.

| Profile | Intended workload | Limits |
| --- | --- | --- |
| [IDB1](store.insi) | One portable snapshot, application settings, a document store or a single tenant | 262,144 bytes and 8,192 rows per snapshot |
| [IDP1](catalog.insi) | A larger local file with random access and grouped atomic edits | 262,144 addressable IDB1 shards with the same per-shard bounds |

IDB1 can run under every portable compiler. The [HTTPS example](../../examples/service/documents.insi)
uses one IDB1 image. IDP1 is a separate server profile. It works with
the [server file adapters](../../compiler/server/README.md) and requires
a host that serializes durable commits. There is no replication, consensus,
SQL parser, transparent encryption or automatic crash recovery. Keep
files private, use the platform's storage protection, and take backups.

## Portable API

Compile `stdlib/native/io.insi`, `stdlib/db/store.insi`, optionally
`stdlib/db/import.insi`, and one application. The following program reads
an existing snapshot and either creates two keys together or fails without
emitting a candidate.

```insi
fn main(n)
    let base = db_import(bytes(0,n))
    let stock = db_set("order:state","pending",0)
    let item = db_set("order:item","42",0)
    if stock * item
        db_export(0)
    else
        fail "Order creation failed."
```

Keys have 1–255 bytes and values have 0–65,535 bytes. Both are binary.
Keys sort lexicographically by unsigned byte, with shorter prefixes first.
Text applications must choose their own Unicode normalization policy.
At most 256 mutations may be staged, using at most 122,752 bytes of
combined key and value data including alignment. Each mutation copies
its arguments into transaction storage. A replacement keeps the previous
copy until the transaction ends. Scalar slots 1000–65519 belong to the
store. Do not overlap them with state from another library.

| Operation | Behavior |
| --- | --- |
| `db_empty(0)`, `db_import(snapshot)` | Start a new database or copy and check an existing image. These two helpers require [import.insi](import.insi). |
| `db_open(0)` | Validate a host-provided image and start or restart a transaction. Reopening discards staged edits. Returns the committed generation. |
| `db_generation(0)`, `db_count(0)` | Current committed generation and current row count including staged edits. Generation starts at zero. |
| `db_require(generation)` | Require a matching database generation. Return 1 on success, otherwise invalidate this transaction. |
| `db_find(key)` | Return a one-based row, or zero on a miss. Binary search follows validation. |
| `db_lower(key)`, `db_prefix(row,prefix)` | First row at or above the key, or count + 1. Test whether an in-range row has the given prefix. |
| `db_version(row)` | Last change generation of this row. A missing row has version zero. |
| `db_key_size(row)`, `db_value_size(row)` | Return the number of bytes. |
| `db_key_byte(row,i)`, `db_value_byte(row,i)` | Read one byte at zero-based index i. Invalid indexes fail. |
| `db_write_key(index,row)`, `db_write_value(index,row)` | Emit raw bytes at the given output index and return the next free index. Escape separately for the output context. |
| `db_set(key,value,expected)`, `db_delete(key,expected)` | Stage a replacement or removal. Return 1 on success, 0 on rejection. |
| `db_error(0)` | First failure. Codes 1–4 mean invalid arguments, revision conflict, deletion of a missing key and exhausted capacity. |
| `db_export(index)` | Write the complete candidate to output and return the next free index. A failed transaction cannot export. |
| `db_commit(0)` | Stage the candidate for the durable host adapter below. Return its generation or 0 for no commit. |

An expected revision of −1 skips the version comparison. Zero requires
absence, and a positive value requires an exact match. For deletion,
the key must also exist. Each successful change is visible immediately
inside the transaction. Newly written rows all use the previous generation
plus one. Insertions and deletions can change every later row number, so
repeat the lookup before using a row after a mutation. The highest
supported per-shard generation is 2,147,483,647.

A failed mutation stops subsequent edits and blocks export. Reads can
still see earlier staged changes until `db_open(0)` resets the transaction.
A host must check the commit result. Failure of the enclosing program
invalidates all candidate bytes. Never replace the source on failure.

## Host agreement

Use a stable cross-process lock spanning the read, validation, all edits
and durable publication. Read the current IDB1 file into native scratch
starting at slot 1024. Set slot 1000 to its exact byte size and clear 1001.
Check for oversize input, short reads and missing or empty existing files.
A size of zero explicitly asks to initialize a new database. A valid
empty database file is 32 bytes.

On a successful `db_commit(0)`, slot 1001 contains the byte size of the
new image at **output offset 524,288**. Keep responses below this offset.
A zero means no publication. Store a candidate in a private, fresh file
on the same filesystem, synchronize its contents, rename it atomically
over the old file, then synchronize the containing directory. Release
the lock before network I/O and acknowledge only a durable success.
Treat an error after replacement as an unknown commit outcome. Re-read
the committed generation before retrying.

## On-disk format

All words are eight bytes in little-endian order. The header contains
four words. The first is `0x31424449` (IDB1), the second is
`generation * 2^32 + byte_size`, followed by row count and checksum.
The sorted directory has two words per row. The first is
`value_bytes * 2^24 + key_bytes * 2^16 + payload_word_offset`. The
second is the row's version. Payloads follow in directory order, key
then value, jointly padded with zero bytes to an eight-byte boundary.
Thus file size is 32 plus the sum over rows of
`16 + 8 * ceil((key_bytes + value_bytes) / 8)`.

The checksum starts at 1 and visits the first three header words, then
each descriptor, version and its payload words. Each word contributes
its low then high unsigned 32-bit half. For each half the update is
`(state * 65599 + half) mod 4294967291`. Validation also checks versions,
exact file length and offsets, ordering, uniqueness and canonical padding.
This check detects accidental damage. It gives no protection against
intentional changes.

## Large indexed catalogs

Compile [catalog.insi](catalog.insi) after the store. Include
[compact.insi](compact.insi) for full validation and rebuilding.
`catalog_open(0)` validates the last 64-byte commit record on FD 3.
For an append, it also checks that the immediately preceding commit
record is valid and has exactly the previous global revision. A compact
root has no predecessor to check.
`catalog_select(key)` reads the three 528-byte directory nodes on one
path and opens only the requested shard. A missing path opens an empty
shard. Ordinary `db_find`, `db_lower` and conditional writes then apply.
`catalog_count(0)` and `catalog_generation(0)` describe the entire file.
`db_count(0)` and `db_generation(0)` describe the selected shard.

The routing hash uses the portion of the key before its first colon,
or the full key when there is no colon. A namespace such as `order42:`
groups related rows into one transaction. The partition function is
deterministic. Unrelated namespaces can collide and share capacity. The
index still compares full keys. Avoid placing every document in one
namespace. Choose independent groups according to access patterns and
enforce untrusted clients' quotas outside this library.

A transaction belongs to one selected shard. Validate **every key**
with `catalog_shard(key)` against the selected shard, including deletes.
`catalog_append(0)` checks the resulting rows and emits a complete delta
on stdout. The delta contains a new IDB1 image of the affected shard,
three updated directory nodes and a commit record. The storage cost is
the new shard length plus 1,648 bytes per edit batch. The old file remains
readable until a writer publishes the delta. Never append a delta to a
different base, even if its global revision matches. An equal-length
wrong-revision base now fails the parent check; the checksum and revision
are not cryptographic proof of base identity. Use a stable lock
around preparation and publication, synchronize the new data and record a
known-good file size for recovery. The [command example](../../examples/db/README.md)
shows private single-writer experiments.

Only selected paths are validated during point reads. Use
`catalog_scan(fsize(3),0)` to validate every reachable shard and directory.
Use `catalog_scan(size,1)` to stream a compact image of a known-good
prefix to a separate empty FD 4. Rebuilding reuses a 256 KiB arena,
preserves the global and local revisions and drops obsolete versions.
Check success and the replacement before publishing it. The file format
is little-endian. The 64-byte IDP1 trailer records the magic,
total byte length, global revision, previous length, updated shard,
live row count, changed shard length and checksum. Each directory node
contains an identity, 64 absolute byte offsets and its checksum. A zero
offset denotes a missing subtree. All referenced data must precede
its parent. Scalar slots 769–993 are reserved for catalog traversal,
including the immediate-parent trailer. The check does not recursively
validate obsolete historical commits; `catalog_scan` validates the
reachable records.

### Optional bounded history audit

Include [lineage.insi](lineage.insi) after the store and catalog libraries.
On the native server file adapter, `catalog_verify_lineage(size,maximum)`
validates the complete IDP1 trailer chain from an explicit known boundary
back to its compact root or initial generation zero. The maximum is the
number of trailers including the head (1–4096). The function returns the
root generation. Invalid head/ancestor, mismatched predecessor revision,
invalid bounds or insufficient record budget fails before returning any
result. It reads inherited FD 3 and uses only the reserved parent-trailer
scratch slots 986–993, without writing or modifying a selected transaction.

The caller must provision a stable read-only file descriptor under its
storage lock. This optional audit checks historical trailer metadata, not
all obsolete payloads, artifact identity, authenticity, or durable fsync.
It does not discover unknown commit boundaries, repair files, or authorize
a publication. Use `catalog_scan` separately to verify all reachable data,
and the existing independently recorded known-good boundary for restoration.
The actual native regression gate covers Linux x86-64.
