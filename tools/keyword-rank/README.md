# Offline literal keyword ranking

Rank a bounded, synthetic catalog of item titles against a user-supplied
literal query. The tool ranks by exact matching words using a simple
explainable score and returns stable JSON. It complements
[catalog-query](../catalog-query/README.md), which filters structured catalog
fields but deliberately has no text ranking. This is a local text primitive,
not a deployed search engine, recommendation service, full-text index,
scraper, crawler or external catalog integration.

## Compile and run

Use verified native Linux x64 and WASI Preview 1 compilers from a trusted
checkout as described in the [compiler target guide](../../compiler/targets/README.md).
The [source composer](source) combines existing flat InsiLang JSON, UTF-8,
output and collection modules with three application modules. Use fresh
output paths.

```sh
set -euo pipefail
test ! -e keyword-rank && test ! -L keyword-rank
tools/keyword-rank/source | "$INSIC" > keyword-rank
chmod 700 keyword-rank
./keyword-rank < tools/keyword-rank/sample.json
```

For WASI with an existing compatible local runner and verified compiler:

```sh
test ! -e keyword-rank.wasm && test ! -L keyword-rank.wasm
tools/keyword-rank/source | "$WASI_RUNNER" "$INSIC_WASM" > keyword-rank.wasm
"$WASI_RUNNER" keyword-rank.wasm < tools/keyword-rank/sample.json
```

The [sample](sample.json) has five synthetic titles and query
`RED café red`. There are two distinct query words and four matching items:
ID 5 has both words; IDs 1, 3 and 7 have one each. The title `redwood`
does not contain the whole word `red`. With a limit of three, the exact
[response](expected.json) returns IDs 5, 1 and 3. The accented uppercase
`CAFÉ` differs from `café`: only ASCII case is folded.

## Contract

One UTF-8 JSON object with exactly four required fields:

| Field | Accepted value |
| --- | --- |
| `version` | The string `keyword-rank-v1` |
| `query` | Nonempty JSON string, at most 128 raw interior bytes, containing 1–8 distinct admitted words after ASCII folding |
| `items` | Array of at most 256 item objects |
| `limit` | Integer 1 through 100 |

Each item has exactly two fields: `id`, a unique integer from 1 through
2,147,483,647, and `title`, a nonempty UTF-8 JSON string with at most 256
raw interior bytes. Raw interior bytes exclude the surrounding JSON
quotes but include JSON escape spellings. Literal and escaped spellings
that fit those bounds match identically and produce the same decoded
title in the response. C0/C1 controls and DEL are refused in query and
title text, including escaped controls. Other Unicode scalars are
preserved. Titles with no matching words are allowed. A catalog with
no items is valid.

The complete input is limited to 61,440 bytes, before any parsing. It
must pass UTF-8 validation; the JSON parser additionally uses 8,192
metadata scratch words. Missing or ambiguous keys, unknown fields,
malformed JSON, inappropriate types, invalid numbers and over-limit
documents are refused rather than inferred. Items are validated even
when they do not match the query or exceed the result limit.

### Literal match and score

A word is a maximal contiguous sequence of ASCII letters, ASCII digits
or Unicode scalars from U+00A0 through U+10FFFF. ASCII punctuation and the
ordinary ASCII space separate words. Only ASCII `A`–`Z` is converted to
lowercase. Non-ASCII scalars retain their exact identity, including
accents, case, combining marks, emoji, non-ASCII punctuation and
nonbreaking spaces. In this deliberately limited tokenizer a run of
such scalars may include punctuation that a language-aware tokenizer
would separate. It neither normalizes Unicode nor performs locale
collation, stemming, transliteration, grapheme or ICU word segmentation.

Each distinct folded query word can contribute exactly one point to
a title if it occurs as a full word. Repeated query words are collapsed;
repetitions in titles never increase points. The score is the integer
number of distinct query words found (1–8). Zero-score items are omitted.
There is no substring, wildcard, fuzzy, semantic or regex matching and
no hidden weighting, frequency or personalization. Any matching item
is admitted; it need not contain every term.

Order is decreasing score, then increasing numeric ID. The result is
independent of catalog ordering and equivalent permutations or repetitions
of the query words. A literal `RED` matches `red` in `red-blue`, not in
`redwood`; a query `café` matches `Café`, not `CAFÉ`, because the
non-ASCII scalar `É` is not folded.

## Response and errors

The compact JSON response ends with LF and contains `version`, `terms`
(the count of distinct query words), `total` (all items with a positive
score before limiting), `count` (returned item count), and `items`.
Each returned item contains its original numeric `id`, decoded `title`
and integer `score`. A valid query with no matches exits zero with an empty
array and zero `total` and `count`. Title text is JSON display data, not
HTML. A downstream caller must apply escaping appropriate to any
different rendering context.

The whole catalog and query are validated before stdout is emitted.
Application refusals exit 2 and write `KEYWORD-RANK-E<code> item <n>`
to stderr; one-based positions refer to the original input catalog array.
Zero denotes a request-wide refusal. The portable runtime may refuse
a larger transport before an application diagnostic is created.

| Code | Meaning |
| ---: | --- |
| 1 | More than 61,440 input bytes |
| 2 | Invalid UTF-8 |
| 3 | Malformed JSON, parse bound, version or top-level schema |
| 4 | Invalid limit |
| 5 | Query type, raw size, control, no words or more than eight distinct words |
| 6 | Item object does not contain exactly two required fields |
| 7 | Invalid or missing item ID |
| 8 | Invalid, empty, over-limit or control-containing title |
| 9 | Duplicate item ID, including nonmatching items |
| 10 | Internal collection-state refusal |
| 11 | More than 256 items (item 257) |

## Bounded implementation

JSON parsing and scalar escape decoding use existing helpers. Admission
decodes query scalars once into 128 words and titles one by one into a
256-word scratch buffer. Word descriptors reference those fixed buffers.
The matcher compares length and normalized scalars and records one
presence bit per query term. This is linear in decoded title length times
the at-most-eight query terms; exact comparison only occurs for whole
words of equal length. No dynamically allocated text vectors or copies
of the entire catalog are required; the JSON parser metadata retains
source nodes in the immutable input.

Every ID is registered in a fixed integer map and matching items are
inserted into a fixed ordered set using unique compound keys
`(8 - score) * 2^31 + id`. All keys are less than 2^35, within signed
64-bit arithmetic, and recover both score and ID. The compact ordered
set has O(m²) worst-case insertion work for at most 256 matches. These
choices prioritize explicit bounded memory and deterministic order;
they do not imply suitability for large searches or a production SLA.

The application reserves 9,888 scalar words (79,104 bytes): 8,192 JSON
metadata words, 1,028 map words, 258 set words, 128 query scalars,
16 term-descriptor words, two counters, 256 title scalars and eight
match flags. This is a scratch reservation rather than measured process
RSS. The usual portable runtime buffers, executable and stack remain
separate. At most 100 titles of 256 raw interior bytes are emitted; even
with JSON escaping the complete output fits the one-mebibyte output
buffer.

The application uses only stdin, stdout and diagnostics. It does not
discover files, navigate websites, request data from a service, alter
a catalog, process personal records or use any real production data.

## Verify

```sh
bash tools/keyword-rank/test.sh "$INSIC" "$WASI_RUNNER" "$INSIC_WASM"
```

For native-only verification, run the same command with only `"$INSIC"`.

The tests replay independently verified frozen synthetic reference data
from `conformance.tsv` and compare two complete deterministic compilations per target, exact sample
bytes, 37 valid reference reports and 40 precise refusals per target.
Coverage includes ASCII word boundaries, duplicates, escaped/literal
Unicode and surrogate pair equivalence, case and normalization
limitations, punctuation, exact byte boundaries, all 256 items, stable
ties, permuted input and query order, invalid UTF-8 and type/size
refusals. Native and WASI must produce identical successful bytes;
application refusals must have exact diagnostics and no partial stdout.

The conformance table contains only inert records: ordinal, expected exit
status, and base64-encoded input, stdout and stderr (a dash denotes zero
bytes). Each record was checked against the previous independent reference
model on native and WASI before freezing its exact bytes. The existing Bash adapter compares the exact byte and status results for
every case without a Python runtime. The previous independent case
generator is not executed by this replay.
