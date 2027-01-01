# Portable core compiler internals

InsiLang native compiler. One process compiles one source buffer.
Slots 0..9 hold input size, cursor, code size, symbol end, relocation end,
entry address, parameter count, bound names, extension count and result type.
Names/kinds 16..38 and 48..70; scoped flag 71, borrowed origin 87; local ownership/provenance states 88..110; current expression provenance 111.
Target kernel slots 72..86; slot 124 encodes twice the selected argument position plus two, with a low delimiter bit for a nonescaping scalar observation; slot 125 is the active owned-vector return declaration flag; slot 126 is the active read-only selection (zero, legacy ordinal 1..8, or 16 plus an 8-bit mask); functions start at 128.
Function records 128..1663, buckets 1664..1919, result-kind plus 64 times the scoped origin parameter index plus 1024 times the scoped declaration flag plus 2048 times the verified owned-vector result flag plus 4096 times the verified read-only selection at slot+2560, links at slot+2561.
Extension records 1920..2047; kinds and links end at 4222.
Enum count 4299, 32 records of 32 words at 4300..5323.
Payload flags 5324..5355, member kinds plus one 5356..6315.
Struct count 6316, 28 records of 19 words at 6317..6848.
The projected WASI frontend uses slots 115..117 for the scalar magnitude and exact literal flag/value, 119 for the one-operation proof, 120..123 for input-base immediate relocation sites, and 6849..6871 for immutable local bounds. These are untouched in native targets.
Call fixups use 6900..47999; WASI literal spans remain 48000..65535.
Portable Linux x64 uses 48000..48012 for scalar-fold recognition and
48013..48099 for its bounded cold-loop ledger: count, at most 17 five-word
records, and tail byte budget. The selector records begin at 48100. These
backend-specific slots are not WASI literal spans.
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

Provenance is compiler-only metadata. Expression entry clears slot 111;
a local load establishes the local's proof only when its state is 1, immutable projection preserves
it, and non-reference result kinds clear it. Infix operations, grouping,
constructors, arrays, vector loops and casts cannot establish a proof.
Function metadata encodes the declared origin parameter index (zero means
no contract). The argument parser captures the proof of precisely that
argument immediately after its expression, carries it in its own recursive
local, and restores the selected proof after evaluating all arguments.
Nested calls cannot replace the selected outer proof. Type signatures and
target dispatch remain unchanged. The declared result kind occupies the
low six bits, and typed forward calls remain rejected. A recursive call may
use its own declared contract; every terminal path is checked before any
compiler output is published. A local whose name is also an enum cannot
establish provenance through enum construction. Each binding, including
hidden slots, clears its provenance before reuse. This is a conservative
immutable origin rule, not a general ownership or effects system.

Server scopes allow only declared scoped callees (including recursion) and
checked core primitives/view operations; registered extensions are rejected.
The declaration flag is recorded before the body, and typed return origin
decoding excludes that flag. No pending forward call can supply a scope
contract. The server vector cursor is independent of the shared tensor
region: x64 private vectors occupy 0x6a0000..0x700000 (output begins at
0x700000, scalar slots at 0x620000); ARM64 private vectors occupy workspace
+0xa0000..+0x100000 (output begins at +0x100000, slots at +0x20000).
The ARM64 embedding ABI requires disjoint host buffers. Mark/restore uses
the hidden stack slot; checked typed vectors cannot be cast or stored as
scalar pointers. Checked scalar I/O and scratch slots are not purity claims.

Local metadata states: 0 ordinary immutable value (unproven origin),
1 caller-rooted reference, 2 fresh unaliased integer vector eligible for
transfer, 3 consumed binding. State 2 is assigned only by direct array or
vector-loop initialization, a checked move, or a direct call to a verified owned-vector function. Every ordinary variable use
clears state 2 conservatively, except a bare local as the first argument of
checked scalar `len` or `at`, or a verified first-vector borrow call. The marker is consumed on owned-local load and reset
at the end of each call; nested index expressions cannot inherit it.
An observation never becomes caller-origin proof.
A contextual `let dst = move src` checks state 2 and integer-vector
kind, emits a normal pointer load, sets src to state 3 and dst to state 2.
A state-3 local cannot be loaded. Terminal conditional and exhaustive match
alternatives may move values independently. The compiler stores all visible
local ownership states in a bounded scalar (two bits per visible local, up
to 46 bits), after evaluating the condition or scrutinee. Each mutually
exclusive sibling restores precisely these states. No runtime state or
extra copy is emitted; alternatives have no continuation join. The
transfer uses no runtime copy or deallocation.
The hidden scope mark and caller-origin checks remain independent.

Owned-vector return contracts are contextual suffixes, checked on every
successful terminal expression before ownership is consumed by its load.
A direct fresh literal, fresh vector loop, bare state-2 local or direct call
to a previously verified function is sufficient. The function metadata
bit 2048 is published only after the complete function body is checked
(including each terminal alternative). Recursion and forward calls cannot
bootstrap this proof. The scoped capability is exactly bit 1024, never
inferred from the owned flag. A bare local proof cannot be established by
a postfix projection or by grouping. No expression provenance in slot 111
is created by the owned contract, and no individual release is introduced.

A borrow declaration requires an integer-vector selected parameter and an
integer or Boolean scalar result. Legacy `borrow` selects ordinal 1; `borrow from name` selects
one declared parameter ordinal 1..8. Multiple explicitly named parameters
encode 16 plus an 8-bit mask with at least two selected ordinals. Every use
of each selected local is checked against the exact argument position and
delimiter in slot 124.
Allowed positions are the first arguments of `len` and `at`, or a selected
argument of a prior verified borrow function. A selected parameter cannot
be copied, moved, nested in groups or passed to an unverified call. The
selection times 4096 is published after the complete body; a recursive or
forward declaration cannot supply its own proof. The caller's ordinary
state-2 load preserves ownership only in the exact checked selected argument.
The argument parser installs that marker only at each selected ordinal and
uses the recorded arity to check its delimiter. All other arguments still
use the normal rules, including any earlier or later alias of the same local.
The old single-ordinal observation encoding remains unchanged; a multi-selection
observation is 4096 + arity*256 + mask. This remains compiler-only metadata.
The flag is separate from scoped capability, caller-origin provenance and
owned results; by itself it does not change allocation or lifetime semantics.
`borrow scoped` sets scoped bit 1024 and the active read-only flag independently.
It requires an integer or Boolean scalar result and no caller-origin parameter. The
hidden cursor follows ordinary scoped mark/restore; the verified selection is still
published only after every body path has passed the read-only checks.


## WASI arithmetic facts

The canonical frontend remains valid native source. Its explicit column-zero
`// @wasm` / `// @end-wasm` regions contain native lines and selected
`//|` replacement lines. The native lexical packer discards those comments;
a bounded InsiLang projection pass selects the replacement lines only for
the WASI target, with checked region nesting and no output on malformed
markers. The ordinary WASI-only proof unit contains the analysis routines.
No native compiler binary or native program lowering changes.

A scalar fact describes an upper bound on absolute value, encoded as one
plus the magnitude (unknown is zero). Only magnitudes up to 2^31−1 are
retained. Decimal and hexadecimal literals supply exact facts; input-byte
reads supply the bound 255. Immutable scalar bindings retain their bound.
Parameters, hidden and payload bindings, branch slot reuse, user calls,
casts, loop indices and accumulators start unknown. A completed loop
does not inherit the last compiled body's proof.

If both operands have a bound, the sum/difference is bounded in magnitude
by 2(2^31−1) and the product by (2^31−1)^2. Both are strictly inside the
signed 64-bit domain. The WASI backend emits the corresponding arithmetic
instruction only for that single proven operation; all other operations
retain their original checked lowering. The resulting fact is retained
only if it fits the original 31-bit domain. A remainder by an exact
nonzero literal provides a finite magnitude of |divisor|−1 where
representable; division cannot increase a known magnitude. Division and
remainder execution are unchanged. The proof changes neither ownership
nor memory bounds, fuel, error handling, or the language's arithmetic
semantics.

For portable CLI argument support, slot 118 records the Linux x86-64
target capability (zero elsewhere). Slot 127 records whether argument
lowering has emitted a call. The Linux ELF target appends its initial
stack-capture shim only when slot 127 is set. These compilation metadata
slots are independent of the generated program's public scratch slots.
