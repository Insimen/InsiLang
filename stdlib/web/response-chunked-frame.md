# Chunked response prefix framing

Include `views.insi`, `response-frame.insi`, and then the optional
`response-chunked-frame.insi`. The extended API adds strict HTTP/1.1
chunked framing without changing the fixed/clean EOF API, its existing
response coding rejection contract, or the complete browser decoder.

`http_response_frame_extended(data,start,cap,eof)` returns the same positive
metadata or negative status convention as [response framing](response-frame.md).
Mode 2 means a complete chunked wire frame. The new
`http_extended_frame_{wire,body,length,mode}` accessors preserve modes 1 and 3,
and also return mode 2 with relative wire length, start of transfer-coded
body, and total decoded payload length. They validate bounded metadata
shape, not underlying data or a capability. Old accessors deliberately
continue to reject mode 2. Payload bytes remain in their original chunk
locations; the returned length is not a contiguous payload span.

Only a single ASCII case-insensitive `chunked` Transfer-Encoding token
is recognized, after trimming spaces/tabs as in the existing header
parser. It cannot coexist with Content-Length or a repeated coding field.
All other header/status/field constraints and fixed/EOF behavior are
unchanged. No extensions, trailers, alternate codings or network I/O
are supported.

Each chunk size is one to sixteen hexadecimal digits, no sign/whitespace,
with CRLF. Conversion checks the next digit before multiplication;
size is at most 65,536. Each nonempty chunk has the declared binary bytes
followed by CRLF. A zero chunk requires one final CRLF, no trailers;
trailing bytes after that terminal delimiter remain unconsumed. Thus the
first complete frame span can precede another message. A partial size,
payload or delimiter returns −1 if more bytes may arrive, −2 for invalid
syntax or truncated clean EOF, or −3 when the configured capacity cannot
contain the frame. An impossible size/extent is rejected as soon as it
can be determined. The existing status/header cap precedence is retained.

The parser neither copies nor decodes payload, writes scratch or output,
allocates vectors, opens files, nor contacts a peer. The caller retains
its original immutable view and controls the clean EOF assertion. This
is a framing query over a supplied prefix, not a stateful stream reader,
network client, TLS implementation, HTTP/2 or HTTP/3.

## Bounded scanner

The header state uses one separate marker (1,048,576), above the maximum
old header state (524,303). The chunking scanner carries only relative
cursor and cumulative payload in a signed integer. These fields are
bounded by 65,536 and occupy less than 2^34; complete metadata starts
above that state range. Negative values terminate. A nonempty chunk
consumes at least six wire bytes, so floor(remaining bounded wire bytes/6)
plus one iterations suffice for all data chunks and the terminal check.
After completion or refusal, the remaining iterations return the state
without additional byte reads. Each size scan is at most 18 bytes.
Header recursion remains capped at 64 fields. Checked length subtraction
precedes delimiter access and cursor advancement.

## Offline verification

The inert independent fixture corpus
`compiler/tests/chunk-frame-fixtures.cases` includes all 151 earlier
transcripts with one intentional coding-result difference, plus new
prefixes, exact raw capacities, binary bodies, offsets, concatenated
frames, size/line/field boundaries, and 10,000 one-byte chunks.
There are 381 transcripts and 4,747 observations, including seven raw
input cases. SHA-256:
`8a1cbcd0e7c910c61a69ced23115a11a9579be54e3caa628984a3e32ebea8317`.

The pure drivers and guard use the same I/O and binary fixture format as
the previous test. Include the optional module after `response-frame.insi`.
The guard consumes exactly
`HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n3\r\nabc\r\n0\r\n\r\nnext`
with real CRLF. Its expected output is A. Fixtures must be replayed
with exact stdout, empty stderr and successful process status. The old
fixture gate and prior compiled artifacts must remain byte-identical.
