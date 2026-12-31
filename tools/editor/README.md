# Local editor diagnostics

`insi-editor` is a deliberately small, local stdio adapter for a trusted
portable InsiLang compiler. It accepts Language Server Protocol (LSP)
messages from one editor connection and publishes direct compiler
syntax/name/type diagnostics for **one open document**, using full-text
changes. It does not require or start a network service. This is not a
complete language server or a published editor extension.

## Run locally

On Linux, use a verified native portable compiler from a trusted checkout.
The launcher requires Bash and GNU coreutils; no package installation,
interpreter service or network access is needed. Run this command as the
editor's stdio language-server command (not as an interactive shell prompt):

```sh
tools/editor/insi-editor /absolute/path/to/verified/insic-linux-x64
```

Configure the editor to send `languageId: insilang`. The adapter compiles
its two InsiLang worker programs in a private temporary directory and
removes that directory on exit. Only the supplied compiler and the two
trusted adapter workers are executed. Source documents are submitted to
the compiler for checking; **the resulting binaries are discarded and
never executed**. The URI identifies the editor buffer and is treated as
an opaque JSON string, never a filesystem path. No file referenced by the
editor is opened, written, or read by the adapter.

The adapter advertises only default UTF-16 positions and full-text
synchronization (`openClose: true`, `change: 1`). It accepts a client
that offers UTF-16 or omits the optional encoding list; an explicit list
without UTF-16 is rejected. The supported lifecycle is:

* `initialize` with capabilities, then `initialized`;
* `textDocument/didOpen` for one InsiLang buffer, version 0 or higher;
* `textDocument/didChange` with one full-text change and a strictly newer
  version; stale/equal versions and notifications for other buffers are
  ignored without publishing or replacing the current document;
* `textDocument/didClose` clears diagnostics and releases the current
  buffer; a subsequent open starts a new version history;
* `shutdown` responds with `null`, followed by `exit`.

Unrelated notifications are ignored; supported-state unknown requests
receive a method-not-supported error. Invalid or ambiguous request
framing, unsupported incremental edits, oversized inputs and an
unmappable compiler outcome terminate the local adapter without
publishing a fabricated diagnostic. No completion, hover, symbol lookup,
formatting integration, multi-document store, workspace/module resolver,
semantic analysis beyond the compiler, incremental edits, cancellation,
automatic file access, TCP transport or other editor feature is advertised.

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
version checks, JSON response generation, compiler diagnostic parsing and
UTF-16 position conversion run in pure InsiLang modules. The editor phase,
current URI token and version are retained by the launcher between worker
invocations. No untrusted content is evaluated by the shell.

Limits: one session, one active buffer, 1,024-byte frame headers, 49,152-byte
frame body, 32,768-byte encoded JSON source-text content (before decoding),
1,024-byte raw URI/ID string tokens, signed 32-bit request integer IDs,
nonnegative signed 32-bit document versions, 4,096 JSON scratch slots,
and at most 4,096 bytes of compiler diagnostics. The trusted compiler is
invoked with a 10-second wall-clock limit per document. Inputs exceeding
the local limits fail rather than being silently truncated. The child
workers still use the compiler's ordinary portable memory bounds. This is
a bounded local tool, not an OS sandbox for hostile compiler binaries or
multi-user untrusted service workloads.

## Verify

```sh
bash tools/editor/test.sh "$INSIC"
bash tools/editor/test.sh "$WASI_RUNNER" "$INSIC_WASM"
```

Python 3 is used **only for synthetic QA**. The Linux native test drives a
real stdio session and checks exact framing, initialization, versioned
error publication, correction, stale/equal version suppression, close,
shutdown, and malformed input refusals. The real compiler checks a
synthetic direct program with `é` and an astral character in a preceding
comment, then the corrected program; the compiler's actual byte cursor is
independently converted to the expected UTF-16 position. The WASI suite
runs both identical pure InsiLang workers and the real WASI compiler, with
exact output and refusal checks. The launcher itself is Linux/native only.
