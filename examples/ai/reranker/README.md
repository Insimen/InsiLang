# InsiRank: bounded INT8 reranking

For each query embedding, InsiRank returns the four candidate rows with the highest
**exact INT8 dot products**. Ties go to the smaller zero-based row ID. The checked
SIMD `dot8` scorer needs four scratch keys (slots 0–3, 32 bytes). That is not total
process RAM. It uses no floating-point arithmetic, scorer heap, score matrix, or
network access to a model.

## Wire format

All fields are little-endian. Each request is one complete stdin frame.
Trailing bytes are not accepted. Weights are supplied by the caller as
the candidate rows, in order.

| Offset | Request field |
| --- | --- |
| 0–3 | ASCII `IRK1` |
| 4–5 | Lane count, u16, 1–256 |
| 6 | Candidate count, u8, 4–128 |
| 7 | Query count, u8, 1–32 |
| 8 onward | Candidate rows, then query rows, contiguous signed INT8 lanes |

The exact input size is `8 + lanes * (candidates + queries)` bytes (at most
40,968). Dimensions and true input length are checked before any row is
read or response is written. The score fits signed i32 even at the widest
valid input. Rejected frames return status 2 and no stdout.

The response is ASCII `IRO1`, query count, the value 4 and two zero
reserved bytes. Exactly four records follow per query, in query/rank
order. Each record is a u8 candidate ID and an i32 score, for a maximum
response of 648 bytes. Invoke with an ordinary local pipe; there is no
file, network or device I/O beyond process stdin/stdout/stderr.

## Build and verify

From a trusted checkout on Linux x86-64 with the pinned compiler as
described in [target seeds](../../../compiler/seeds/README.md), put
the executable's absolute path in `$ic`. Use a new scratch directory.

```sh
set -euo pipefail
umask 077
src=examples/ai/reranker
work=$(mktemp -d)
cat "$src"/{rank,cli}.insi | "$ic" > "$work/insi-rank"
cat "$src"/{rank,repeat}.insi | "$ic" > "$work/insi-repeat"
cat stdlib/native/io.insi "$src/fixture.insi" | "$ic" > "$work/fixture"
chmod 700 "$work"/{insi-rank,insi-repeat,fixture}

printf '\001' | "$work/fixture" > "$work/batch1"
printf '\040' | "$work/fixture" > "$work/batch32"
"$work/insi-rank" < "$work/batch1" > "$work/out1"
"$work/insi-rank" < "$work/batch32" > "$work/out32"
printf '%s  %s\n' \
    5f8b33eeea46eefb0a41d2371686e70cb619008855c8a0ad07a00e08419a5778 "$work/out1" \
    bcfcc91f8ae345778be8b6a49628fe18b003d55cd581997a9bafe1e34fc56a58 "$work/out32" |
    sha256sum --check
{ printf '\002\000'; cat "$work/batch32"; } | "$work/insi-repeat" | cmp - "$work/out32"
status=0
{ cat "$work/batch1"; printf '\000'; } | "$work/insi-rank" > "$work/rejected" || status=$?
test "$status" -eq 2 && test ! -s "$work/rejected"
```

The fixture uses the same 64 candidate rows and 128 lanes for each batch
width, with an identical first query. Both generations are deterministic.
The repetition command is **benchmark-only**: prepend a u16 from 1 to 512
to the frame. It revalidates and reranks the entire input for each pass and
emits only the last result.

[Measurements and offline replay](benchmark.md) describe the isolated
reference, comparative numbers and boundaries. This is a local kernel,
not a production integration, a text embedding model, or evidence for
every model, platform or deployment.
