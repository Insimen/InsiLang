# Bounded byte-level tokenizer

Encode or decode UTF-8 with a supplied table of ranked Byte Pair Encoding (BPE)
merges. Initial token IDs are the byte values 0–255. Merge row `r` adds token `256 +
r`. There is no normalization or word splitting, so spaces, embedded NUL, line breaks,
combining marks, and emoji round-trip exactly. A token may contain part of a UTF-8
sequence, but the original and decoded text must both be valid UTF-8.

Unlike the source lexer, this tokenizes model text according to a vocabulary.
It does not train or download a vocabulary, add special tokens or apply a
checkpoint's tokenizer rules. It is **not** a drop-in tokenizer for a
stock Llama, SentencePiece or GPT checkpoint. The
[legacy Llama driver](../llama.insi) still expects external token IDs that
match its own checkpoint; this change does not touch inference.

## Format

One request is read all the way to EOF. All integers are little-endian.

| Offset | Common header |
| --- | --- |
| 0–3 | `IBE1` to encode, `IBD1` to decode |
| 4–5 | Number of merge rows: 0–256 (u16) |
| 6–7 | Text byte count for encode, or token count for decode: 0–1024 (u16) |
| 8 onward | Exactly four bytes per merge: left ID u16, right ID u16, in priority order |
| After merges | Exactly the declared UTF-8 bytes (encode) or u32 IDs (decode) |

A merge may only reference literal bytes or earlier rows; duplicate pairs
are rejected. A token cannot expand beyond 1024 bytes. In decode mode all
IDs and the aggregate expansion must fit the supplied table and the 1024-byte
output limit. There are no trailers, aliases or implicit extensions.

Encoding emits `IBT1`, token count u16, reserved u16 zero, then that many
u32 IDs. To decode, use the same merge table and wrap those IDs in an
`IBD1` frame. Decoding emits the original UTF-8 bytes without an added
header or newline. Empty text and an empty token stream are allowed.
Invalid input exits with status 2 and no stdout. There is no state sharing
between requests. The internal `ibp_*` helpers assume that the command
owns the documented scratch range; direct calls are not a public interface.

## Ranking and bounds

Start with the UTF-8 bytes as token IDs. Pass through the merge table in
rank order, applying each pair from left to right without overlap. This
agrees with choosing the lowest ranked present pair and its leftmost
occurrence repeatedly: replacing two tokens with one newly ranked token
can create adjacent pairs only with that new ID, and earlier ranks cannot
reference it. The scan compacts one fixed scratch region in place, never
writing ahead of the read position. Token expansion is acyclic by
construction. There is no external runtime, library dependency, file I/O,
network access or process spawning inside the command.

The tokenizer can address 1,537 eight-byte scratch slots (12,296 bytes)
including dictionary metadata and the UTF-8 continuation state. This is
not the process's peak memory. Successful encode/decode frames are at most
2,056/5,128 bytes. Encode output is at most 4,104 bytes; decode output is
at most 1,024 bytes. On this intentionally small profile, validation uses
a bounded quadratic duplicate check on the merge table and the encode
scan is bounded by merge count × input bytes.

## Build and check

Use the existing pinned [portable Linux x64 seed](../../../compiler/seeds/README.md)
from a trusted checkout, then set `$ic` to the decoded executable's
absolute path. Run at the root of the repository.

```sh
set -euo pipefail
umask 077
work=$(mktemp -d)
src=examples/llm/tokenizer
cat stdlib/native/{io,binary,utf8}.insi stdlib/llm/bpe.insi "$src/main.insi" |
    "$ic" > "$work/bpe"
chmod 700 "$work/bpe"
# One merge: ASCII a (97) + b (98) becomes token 256.
printf 'IBE1\001\000\004\000a\000b\000abab' | "$work/bpe" > "$work/ids"
printf 'IBT1\002\000\000\000\000\001\000\000\000\001\000\000' | cmp - "$work/ids"
{ printf 'IBD1\001\000\002\000a\000b\000'; tail -c 8 "$work/ids"; } |
    "$work/bpe" > "$work/text"
printf abab | cmp - "$work/text"
status=0
printf 'IBE1\001\000\004\000a\000b\000ababX' |
    "$work/bpe" > "$work/rejected" || status=$?
test "$status" -eq 2 && test ! -s "$work/rejected"
```

The same source bundle compiles through the [WASI seed](../../../compiler/targets/wasm.md).
No Node code or model package is required to build or run the Linux command.
The conformance run used Node's existing WASI Preview 1 runner for the
WebAssembly build.

## Verification

The independent oracle repeatedly recomputes all present pair ranks and
chooses the lowest rank and leftmost tie, rather than using the production
one-pass-per-rank implementation. An additional check expands its IDs and
compares reconstructed UTF-8 bytes. Two separately compiled Linux
executables and two WASI artifacts each matched byte-for-byte.

| Tested build | Size | Explicit + generated round trips | Exact encoded/decoded outputs | Invalid frames refused |
| --- | ---: | ---: | ---: | ---: |
| Linux x64 | 10,037 bytes | 15 + 1,024 | 2,078 | 35 |
| Linux x64, trimmed | 8,599 bytes | 15 + 1,024 | 2,078 | 35 |
| WASI Preview 1 | 8,088 bytes | 15 + 32 | 94 | 35 |

Tests included overlapping pairs, reversed ranks, no merges, 256 merges,
deep expansion, text at the 1024-byte limit, combining marks, NUL, multiple
scripts, emoji, invalid UTF-8, unsupported IDs and truncated or extra
framing. The table measures correctness and artifact size, not production
throughput, peak process RAM, token-model compatibility, or generation quality.
