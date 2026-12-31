# Report conformance worker

Compile native/io.insi, native/base64.insi (from stdlib),
decode-field.insi and report-check.insi in that order, with a verified
portable Linux x86-64 or WASI compiler. The worker consumes actual process
arguments and reads binary input from standard input. It opens no files and
runs no child processes. The host still supplies captured outputs and exit
status from the actual report, verifies the fixture count, and selects
each complete chunk of both streams. No fixture is interpreted as code.

## Decode

Invocation: report-check decode ORDINAL SEGMENT

ORDINAL is a canonical positive ASCII decimal integer from 1 to
1,000,000. SEGMENT is whole, more, or last. Standard input must be one
canonical Base64 field, or a group-aligned segment. The whole-field dash
denotes empty bytes. A nonfinal more segment must contain exactly 32,768
encoded bytes and no equals sign. The last segment accepts up to 32,768
encoded bytes and cannot use the dash sentinel. All segments must be
nonempty; complete whole fields may be up to 65,536 encoded bytes. The
standard Base64 decoder refuses noncanonical padding and invalid bytes.
Each successful invocation emits only the decoded bytes of that segment.

## Compare

Invocation: report-check compare ORDINAL WANT_EXIT ACTUAL_EXIT WANT_SIZE
ACTUAL_SIZE OFFSET STREAM

The eight operands follow the executable name. Ordinal is as above.
The expected exit must be 0 or 2, and the actual process exit is an integer
from 0 to 255. Sizes are complete captured lengths in bytes (0 through
1,048,576), and OFFSET is a multiple of 32,760, within the selected
complete stream. STREAM is out or err. If the sizes or process exit
differ, the comparison refuses. Otherwise, concatenate exactly
min(32,760, size - offset) bytes of the expected stream and the same
number of bytes of the actual stream into standard input. An empty stream
has offset 0 and an empty frame. A nonempty stream cannot use an offset at
its end.

Success exits 0, with zero stdout. A bad mode, malformed argument,
noncanonical field, mismatched byte, status, length, incomplete/excess
frame, or invalid offset exits 2, publishing no stdout. Binary comparisons
use exact bytes, not Unicode text or shell strings. A complete host
comparison must submit every consecutive chunk (including the final
short chunk), for both stdout and stderr. The worker checks each frame
rather than persisting invocation state.

The CSV, catalog-query, inventory-reconcile, keyword-rank and
order-summary gates reuse the same native worker to compare both native
and WASI report process outputs on Linux x86-64. Their frozen independent
fixtures, case counts, expected exit statuses, deterministic builds and
sample checks remain unchanged. CSV additionally retains its original
decoder execution on actual WASI. Both decoders share the same pure
field operation. The external WASI runner's existing one-module
interface is unchanged. Other native hosts retain stdin-only decoding
and host comparison until they have process-argument primitives.

The existing CSV test script now shares only the transitional host
functions when sourced by these gates. It does not execute a test or
modify host state merely by being sourced. Order-summary still uses its
original locked package builds and independently verifies the pinned
compiler seed before compiling the trusted conformance worker. There is
no new shell source file or report application source change.
