# Portable core compiler internals

InsiLang native compiler. One process compiles one source buffer.
Slots 0..9 hold input size, cursor, code size, symbol end, relocation end,
entry address, parameter count, bound names, extension count and result type.
Names/kinds 16..38 and 48..70; scoped flag 71, borrowed origin 87; proven caller-owned locals 88..110.
Target kernel slots 72..86; functions start at 128.
Function records 128..1663, buckets 1664..1919, kinds/links at slot+2560/+2561.
Extension records 1920..2047; kinds and links end at 4222.
Enum count 4299, 32 records of 32 words at 4300..5323.
Payload flags 5324..5355, member kinds plus one 5356..6315.
Struct count 6316, 28 records of 19 words at 6317..6848.
Call fixups use 6900..47999; WASI literal spans remain 48000..65535.
Chunk whitespace/comments for bounded recursion.
Keywords packed exactly; identifiers compare full spelling.
Buckets 1664..1919; kind/link +2560/+2561.
Struct kinds 36..63 remain distinct from every enum and other scalar kind.
Extension slots 1920..2047: arity/address.
Only forward integer results may be unresolved.
Kinds: int=0, bytes=1, int view=2, bool=3, enums 4..35, structs 36..63.
Optimize only complete in-range decimal indices.
The signature stores arity above eight six-bit parameter kinds.
Terminal exhaustive enum matching. Evaluate the scrutinee once and save its
immutable value. Each case is an ordinary terminal function body.
Reject forged views before target dispatch.
The loop stack holds index, exclusive limit and accumulator or vector address.

Provenance is compiler-only metadata. The parser accepts a local identifier followed by zero or more immutable field/payload projections; the full expression must end on the same line. A local whose name is also an enum cannot establish provenance through dot syntax because enum construction takes precedence. Each binding, including hidden slots, clears its provenance before reuse; only the named header parameter, proven immutable aliases, and proven match payloads establish it. Scalar results remain governed by the existing exact type checks.
