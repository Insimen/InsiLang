# Local editor diagnostics, symbols, folding, hover, completion, highlights and formatting

`insi-editor` is a deliberately small, local stdio adapter for a trusted
portable InsiLang compiler. It accepts Language Server Protocol (LSP)
messages from one editor connection and publishes direct compiler
syntax/name/type diagnostics for **one open document**, using full-text
changes. It also returns a read-only lexical declaration outline and
line-only folding ranges, lexical declaration hovers and bounded
completion of same-document declaration names, lexical text highlights and
verified whole-document formatting for that same buffer. It
does not require or start a network service. This is not a complete
language server or a published editor extension.

## Run locally

On Linux, use a verified native portable compiler from a trusted checkout.
The launcher requires Bash and GNU coreutils; no package installation,
interpreter service or network access is needed. Run this command as the
editor's stdio language-server command (not as an interactive shell prompt):

```sh
tools/editor/insi-editor /absolute/path/to/verified/insic-linux-x64
```

Configure the editor to send `languageId: insilang`. The adapter compiles
its four InsiLang editor worker programs and the existing pure formatter in a private temporary directory and
removes that directory on exit. Only the supplied compiler and the four
trusted adapter workers and the existing formatter are executed. Source documents are submitted to
the compiler for checking; **the resulting binaries are discarded and
never executed**. The URI identifies the editor buffer and is treated as
an opaque JSON string, never a filesystem path. No file referenced by the
editor is opened, written, or read by the adapter.

The adapter advertises default UTF-16 positions, full-text synchronization
(`openClose: true`, `change: 1`), `documentSymbolProvider: true` and
`foldingRangeProvider: true`, `hoverProvider: true` and an empty
`completionProvider` options object (manual invocation, no trigger
characters or resolve provider), `documentHighlightProvider: true`, and
`documentFormattingProvider: true`. It accepts a client that offers UTF-16
or omits the optional encoding list; an explicit list without UTF-16 is
rejected. The supported lifecycle is:

* `initialize` with capabilities, then `initialized`;
* `textDocument/didOpen` for one InsiLang buffer, version 0 or higher;
* `textDocument/didChange` with one full-text change and a strictly newer
  version; stale/equal versions and notifications for other buffers are
  ignored without publishing or replacing the current document;
* `textDocument/documentSymbol` and `textDocument/foldingRange` use the
  currently accepted version of the open buffer; other URIs are rejected;
* `textDocument/hover` accepts a UTF-16 position in that same retained
  buffer and returns only lexical declaration-name information;
* `textDocument/completion` accepts a UTF-16 cursor in that buffer and
  returns exact-prefix lexical declaration-name completion items;
* `textDocument/documentHighlight` returns bounded lexical text highlights at a UTF-16 position in the retained document;
* `textDocument/formatting` returns either an empty edit list or one verified
  whole-document edit for the currently retained buffer;
* `textDocument/didClose` clears diagnostics and releases the current
  buffer; a subsequent open starts a new version history;
* `shutdown` responds with `null`, followed by `exit`.

Unrelated notifications are ignored; supported-state unknown requests
receive a method-not-supported error. Invalid or ambiguous request
framing, unsupported incremental edits, oversized inputs and an
unmappable compiler outcome terminate the local adapter without
publishing a fabricated diagnostic. No semantic or cross-document completion, reference hover, definition
lookup, cross-document or workspace symbols, range/on-type formatting,
multi-document store, workspace/module resolver,
semantic analysis beyond the compiler, incremental edits, cancellation,
automatic file access, TCP transport or other editor feature is advertised.

## Document outline

A `textDocument/documentSymbol` request returns a flat array of LSP
`DocumentSymbol` records in source order. Each name is the original ASCII
identifier (up to 48 characters). The supported kinds are function (12),
enum (10), and struct (23). There is no `type` alias declaration in the
current grammar; the outline does not invent one. Column-zero declarations
and the exact `export fn`, `export enum`, `export struct` and `[T]` /
`[T,E]` forms of the module and generic prepasses are recognized.
Module files still receive direct-compiler diagnostics; this feature does
not add module compilation or import resolution to the editor adapter.

The selection range covers just the declaration name. The declaration
range starts at column zero of its header and ends at the end of the last
nonblank, noncomment indented row before the next top-level noncomment
row, or at the header end when no body row is present. This is a lexical
outline, not a scope or type graph. Recognizable declarations remain
visible in partially edited documents; a listed header may have semantic
or other compiler errors. Indented lookalikes, comment lines, text
literals, unsupported declaration prefixes, missing names/parameter
delimiters and non-ASCII names are not symbols. It creates no nested
members or generated specializations. Text literals in the admitted
language are single-line, so a malformed line is recovered independently
of later declaration headers.

Both ranges use zero-based UTF-16 code-unit positions. LF and CRLF are
recognized as line endings; lone CR is recovered as an editor line break
even though the direct compiler rejects it. UTF-8 is validated once, then
the source is scanned linearly. The outline worker receives only a
dispatch-selected mode, the already retained buffer and an opaque
validated request ID; it never opens an editor-supplied path or invokes
the compiler. Wrong or closed
documents return a parameter error. Empty or comment-only buffers return
an empty array. More than 180 recognized declarations returns an explicit
bounded error, never a truncated list. This leaves the entire response
below the existing 49,152-byte frame cap even with maximum identifier,
position and request-ID sizes. No additional cache, file
index, workspace scan, or background worker is used.

## Folding declaration bodies

A `textDocument/foldingRange` request uses the **same lexical declaration
scanner** and retained document as the symbol request. It returns a flat
array of LSP `FoldingRange` records in source order. Each range contains
only zero-based `startLine` and `endLine`: the declaration header line
through the last significant indented body line. The header remains the
fold's visible start. A declaration with no significant body, or whose
range occupies only one line, contributes no fold. Trailing blank and
standalone comment lines are excluded. Lines inside a body may contain
other indentation or comments, but there are no separate nested-block,
comment, import-list, or arbitrary region folds.

For example, the following buffer has one range from line 0 to line 2:

```insi
fn main(n)
    let value = n + 1
    value
```

```json
[{"startLine":0,"endLine":2}]
```

Character fields, a folding kind and collapsed text are not supplied;
line-only ranges are suitable for clients that prefer line-only folding.
The local 180-declaration limit applies before one-line declarations are
filtered, so an excessive document yields the same explicit bounded error
rather than a partial list. Client range-limit hints do not change this
fixed local bound. Wrong or closed URIs return a parameter error, and
stale document notifications cannot change the returned ranges. Folding
does not invoke the compiler, discover files, or maintain another index.

## Lexical document highlights

`textDocument/documentHighlight` returns source-order LSP
DocumentHighlight records of kind Text (1) for complete, case-sensitive
ASCII identifier spellings matching the token under the cursor. This is a
local lexical feature, **not** semantic reference lookup, scope resolution,
rename support or a cross-document index. The position must be inside the
token, not at its exclusive end. Tokens touching non-ASCII identifier bytes,
numeric-leading words, overlong identifiers and reserved/common grammar
keywords are not highlighted. Quoted text and line comments are excluded;
single-line malformed quotes recover at the next line. UTF-8 and UTF-16
boundaries follow the existing position mapper. Empty or non-token
positions return an empty list. More than 180 matching tokens returns a
bounded parameter error rather than a partial list. The current buffer is
scanned linearly with two passes; no compiler invocation, filesystem
operation, persistent index, or new worker is introduced.

## Lexical declaration hover

`textDocument/hover` operates only on the same single retained document.
Place the cursor within the exact ASCII name of a declaration admitted by
the outline scanner (`fn`, `enum`, `struct`, admitted export/generic forms).
The result contains the literal header row as `plaintext` and a range for
just that declaration name. A header exceeding 512 bytes displays the
name only; no source is cut through a Unicode character. Comments in a
header remain literal plain text. The feature returns `null` for other
valid positions, including references, parameters, keywords, and body
text. An out-of-bounds cursor or UTF-16 position splitting a surrogate
pair returns a parameter error; CRLF and Unicode preceding lines use the
same validated position mapper as diagnostics. For example:

```json
{"jsonrpc":"2.0","id":49,"result":{"contents":{"kind":"plaintext","value":"fn main(n)"},"range":{"start":{"line":0,"character":3},"end":{"line":0,"character":7}}}}
```

This is a lexical preview, not type inference, reference resolution,
semantic validation, a documentation resolver, or cross-file hover. A
partially edited header may still be admitted by the shared lexical
scanner even when the compiler rejects it. No extra filesystem access,
compiler invocation, cache, or persistent worker is needed for a hover
query. Position and source lengths are bounded to 32,768, and it scans
only the retained text to identify the selected row.

## Complete local declaration names

`textDocument/completion` returns an array of literal declaration names
from the same retained buffer. The cursor must sit at the end of a
nonempty ASCII identifier prefix (1–48 characters) in a physical line.
The prefix must start with an ASCII letter or underscore; a cursor inside
an identifier, directly adjacent to a non-ASCII byte, or in an empty
prefix produces an empty list. For conservative recovery during editing,
any single or double quote or `//` marker before the cursor on that
line also yields an empty list, even after a closed string. UTF-16
positions that are invalid or split a surrogate pair return a parameter
error; LF, CRLF and lone CR use the shared position mapper.

Only declaration names recognized by the existing outline scanner are
considered, including the exact admitted export/generic header forms.
Names are matched by case-sensitive byte prefix and returned in source
order, keeping the first occurrence of identical names. This is lexical
admission rather than scope, import, type or visibility analysis. It can
suggest a declaration before or after the cursor, including a partially
edited header admitted by the scanner. It does not complete arguments,
properties, snippets, keywords, or external symbols. The result is a
plain `CompletionItem[]` with `label`, LSP kind (Function 3, Enum 13,
Struct 22), and a `textEdit` replacing exactly the typed prefix. For
example, assuming `fn sample(n)` appears in the buffer, a cursor after
`    sa` on line 4 returns:

```json
{"jsonrpc":"2.0","id":59,"result":[{"label":"sample","kind":3,"textEdit":{"range":{"start":{"line":4,"character":4},"end":{"line":4,"character":6}},"newText":"sample"}}]}
```

The request accepts `textDocument` and `position`, optionally also the
manual-invocation context `{"triggerKind":1}`. Other contexts and
unsupported fields receive a parameter error. Unmatched prefixes,
comments and strings produce an empty list. A wrong or closed URI yields
an error; the current accepted version is the only source. The existing
180-declaration bound applies during an eligible prefix query, including
nonmatches and duplicate declarations. Excess declarations produce an
explicit error, never a truncated list. Deduplication uses up to 180
scratch slots and bounded comparisons against emitted labels; the largest
valid response fits the existing 49,152-byte frame cap. There is no
additional persistent index, file discovery or compiler execution for
completion requests. Client display ordering may differ from the wire
array order.

## Verified whole-document formatting

`textDocument/formatting` accepts only `textDocument: {"uri": ...}` and
`options: {"tabSize":4,"insertSpaces":true}` with exactly those fields.
Duplicate decoded keys, alternative indentation, optional extra options,
wrong or closed URIs, and unsupported settings receive a parameter
error. The URI remains opaque; no file is opened at the URI.

The adapter formats the **retained complete portable program** using the
existing pure [formatter](../format). With the exact same trusted
compiler it requires successful, nonempty, byte-identical original and
formatted binaries with empty compiler stderr, and an exact second
formatting pass that changes no byte. It never executes either document
binary. Invalid or unsupported programs, excessive bounds, compiler or
formatter refusal and unstable formatting yield an explicit parameter
error, not a partial edit. This is not a package/workspace formatter.

The result is `[]` for unchanged bytes, or exactly one `TextEdit` from
zero-based UTF-16 position (0,0) through the original buffer's validated
EOF, replacing it with the verified canonical bytes. Original and
canonical UTF-8 are checked by the pure result worker. CRLF and
supplementary Unicode use the existing UTF-16 mapper. A changed edit
must fit a 65,536-byte combined worker record (including the opaque ID
and decimal original length) and the exact 49,152-byte escaped JSON
response cap; unchanged data uses a single-copy record. No edit is
silently truncated. The original buffer remains unchanged until a
separate admitted newer `didChange`; repeated formatting of the same
version returns the same edit. No automatic write, range/on-type
formatting, external program execution, project import resolution or
multi-document state is added.

## Diagnostic meaning and resource limits

The direct compiler emits `Insi E<code> at byte <offset>: <message>` on
ordinary compiler errors. For a recognized diagnostic, the adapter uses the
actual zero-based byte cursor to obtain the UTF-16 editor line and column
with [the position mapper](../../stdlib/editor/README.md#default-lsp-utf-16-positions).
It publishes a **zero-length range** at that reported cursor because the
compiler does not supply a verified token end. It does not claim the
complete underline span, infer a column for lowered/generated modules, or
invent a location for a silent failure. A successful direct compile with
empty stderr publishes an empty diagnostics array for the new version.
Close publishes an empty unversioned array. A malformed diagnostic or byte
cursor that splits Unicode/CRLF is rejected, not rounded or guessed.

The native launcher performs only bounded stdio transport, compilation
and temporary-file orchestration. Request parsing, URI comparison,
initialization capabilities, synchronization/state admission decisions,
version checks, shared lexical symbol/folding, hover and completion
scanning, JSON response generation, compiler diagnostic parsing and UTF-16
position conversion run in pure InsiLang modules. The editor phase,
current URI token and version are retained by the launcher between worker
invocations. No untrusted content is evaluated by the shell.

Limits: one session, one active buffer, 1,024-byte frame headers, 49,152-byte
frame body, 32,768-byte encoded JSON source-text content (before decoding),
1,024-byte raw URI/ID string tokens, signed 32-bit request integer IDs,
nonnegative signed 32-bit document versions, 4,096 JSON scratch slots,
at most 4,096 bytes of compiler diagnostics, and at most 180 recognized
declarations per outline or eligible completion query, and at most 180 matching lexical highlights. The trusted
compiler is invoked with a 10-second wall-clock limit per document. Inputs exceeding
the local limits fail rather than being silently truncated. The child
workers still use the compiler's ordinary portable memory bounds. This is
a bounded local tool, not an OS sandbox for hostile compiler binaries or
multi-user untrusted service workloads.

## Verify

```sh
bash tools/editor/test.sh "$INSIC"
bash tools/editor/test.sh "$WASI_RUNNER" "$INSIC_WASM"
```

The fixed synthetic regression fixtures preserve all invocations from the
independently asserted lifecycle suite at revision
`63d86a1382d64d44b636b56e15df61883b90308f`. Each line stores a target, exit
status, stdout comparison mode, and base64/gzip-encoded stdin, expected
stdout and expected stderr. This is inert input/output data, not a
program or executable. The guest remains the InsiLang editor workers;
the supplied trusted compiler still actually checks the synthetic invalid
and corrected documents. Successful compiler output is checked nonempty
rather than compared across platforms and is never executed. The invalid
compile must reproduce the exact diagnostic cursor, and the diagnostic
worker must map it to the exact independently verified UTF-16 position.

Both native and WASI replay 220 worker/compiler invocations (196 success,
24 refusal) with exact inputs, statuses, stderr and worker output bytes.
The native Linux launcher also executes eleven real stdio transcripts
(six successful sessions and five explicit refusals). These preserve
initialization, versioned error publication, correction, stale/equal
version suppression, close, shutdown, malformed input refusals, retained
symbols, folding, hover, completion, lexical highlights, Unicode bounds, strict formatting options, UTF-16 EOF, exact escaped
response cap, repeated immutable formatting and byte-counted response frames. The original independent semantic assertions validated
the snapshots before they were frozen; native and WASI worker bytes were
verified identical.

The existing Bash QA adapter uses base64, gzip and cmp to transport and
compare bytes. Each invocation has a 30-second deadline. No Python source
or Python interpreter is required for replay. The launcher itself remains
Linux/native only; a runner-prefixed invocation tests workers and compiler
without asserting stdio transport on that host.
