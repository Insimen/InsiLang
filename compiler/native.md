# Native language and executable format

This page documents the single-file Linux x86-64 compiler and the
[modular frontend](core.insi). Its [target guides](targets/README.md) cover the other
instruction sets, file formats and runtime entry points.
The optional [server profiles](server/README.md) add larger input buffers,
tensor storage and floating-point arithmetic. Linux x86-64 also supports
parallel CPU workers.

The [self-hosting compiler](README.md) implements a bounded InsiLang
dialect. The [compiler source](insic.insi) and [language
tests](tests/language.insi) are complete programs for this dialect.
Earlier expression, model and web target experiments have different entry
points and limits.

## Modular language

Use a [current seed](seeds/README.md) for these features. They are
available across the seven outputs and the optional server profiles.
The original single-file bootstrap compiler implements the smaller
source contract below.

```insi
fn field(line: [byte]) -> [byte]
    let split = find8(line, 0, len(line), 61)
    if split < len(line) && at(line, 0) != 35
        slice(line, split + 1, len(line) - split - 1)
    else
        ""
```

For `field("mode=fast")` the result borrows the four bytes of `fast`.
An empty input skips the read at index zero. Neither operation allocates
a vector. The view remains valid for the lifetime of the invocation.

| Tightest to loosest | Meaning |
| --- | --- |
| Calls and parentheses | Grouping and evaluated arguments |
| `* / %` | Checked multiplication, truncating division and signed remainder |
| `+ -` | Checked addition and subtraction |
| `== != < <= > >=` | Scalar comparisons |
| `&&` | Evaluate the right operand only if the left is nonzero |
| `\|\|` | Evaluate the right operand only if the left is zero |

All binary operators associate left to right. Both operands are
type-checked even when the right side is skipped. Logical results are
always 0 or 1. A nonzero remainder has the sign of the dividend.
`-17 % 5` yields −2 and `-9223372036854775808 % -1` yields 0.
Division and remainder by zero fail. Hex literals accept `0x` or `0X`
and up to 16 digits representing a nonnegative signed 64-bit integer.

### Boolean values (modular compiler)

The distinct `bool` type contains only `true` and `false`. Use it in
parameters and function results, and explicitly convert between integers
and booleans. `bool(value)` is false for integer zero and true for any
nonzero integer; `int(value)` converts a boolean to 0 or 1. Both casts also
accept their own type unchanged.

```insi
fn enabled(count: int) -> bool
    bool(count > 0)

fn both(a: bool, b: bool) -> bool
    a && b

fn main(n)
    int(both(enabled(n), true))
```

Boolean equality, inequality and short-circuit `&&` and `||` require two
boolean operands and return a boolean. Arithmetic, ordering, integer arrays,
and scalar primitives do not accept booleans without conversion.
Integer-only comparisons and logical operators retain their original integer
results for compatibility. A conditional accepts either kind. Declare
boolean-returning functions before their first use; only integer-returning
functions can be forward-referenced. The entry function still takes and
returns an integer. No new representation is exposed across host ABIs.

### Nominal enum values (modular compiler, flat source)

An `enum` names a finite set of values. Declare it before using the type
and write one distinct member per four-space-indented line. Use qualified
members, explicit parameter/result types and inferred local bindings.

```insi
enum Mode
    idle
    running
    stopped

fn choose(active: bool) -> Mode
    if active
        Mode.running
    else
        Mode.idle

fn main(n)
    let mode = choose(bool(n))
    if mode == Mode.running
        1
    else
        0
```

Every enum is a different type, even when two names contain identical
members. Plain enums support equality and inequality only for values of the same enum
and return `bool`. Other arithmetic, ordering, integer-array, primitive
and conditional operations reject enum values. Explicit `int(value)`
returns the zero-based declaration ordinal; no inverse cast or implicit
integer-to-enum conversion exists. A value is represented by one scalar
word, so existing native calling conventions are unchanged. Enum-returning
functions must be declared before use. The bounded flat compiler accepts
up to 32 enum types, 30 members per type and 512 total top-level declarations.
The [optional namespace resolver](modules/README.md#namespaced-enums) supports
private and exported enums, qualified imported types and members. Declare enums
before functions that use them, and use direct imports. The resolver retains the same 32-enum and 28-struct limits plus its own module and function admission limits. Payload-bearing enum rules are described below.
Terminal exhaustive enum matching is supported as described below.

### Scalar enum payloads

A variant may contain one typed value, declared with a type in parentheses.
If any variant carries a payload, the enum becomes a tagged immutable record.
Construct a payload variant with its typed argument; construct a nullary
variant without parentheses. For example:

```insi
enum Outcome
    ok(int)
    err(int)
    pending

fn divide_safe(n, d) -> Outcome
    if d == 0
        Outcome.err(7)
    else
        Outcome.ok(n / d)

fn main(n)
    let value = divide_safe(130, 2)
    if int(value) == 0
        value.ok
    else
        value.err
```

`int(value)` returns the zero-based variant tag (not the record address).
Use the tag to distinguish expected results from errors. A projection such as
`value.ok` has its declared type and checks the actual variant at
runtime. Selecting the wrong variant fails before buffered stdout drains;
a nullary variant has no payload to project. A payload can be an integer,
boolean or previously declared nominal type (plain enum, payload enum or struct).
Nested values retain their exact nominal type. Self references, forward type
references, and view fields are rejected; the declaration graph is acyclic.
Payload construction, parameter and result types, and variants are nominal.

Payload enums do not support equality, integer arithmetic, boolean casts,
raw array/byte operations, implicit conversions, or mutable fields. Plain
enum representation and operations are unchanged. Payload-bearing enums use
the same checked allocation arena as records. The compiler's fixed scratch
allocation stays the same; payload flags and member type metadata are bounded.
This provides an explicitly tagged and checked recoverable value pattern;
the flat native compiler does not yet accept general generics or exception unwinding. The [module specialization pass](modules/README.md#scalar-generic-nominal-types) supplies bounded specialized Option and Result types at build time. The [module resolver](modules/README.md#scalar-payloads-across-modules)
supports typed payload declarations and constructors across explicit direct imports.

### Exhaustive enum matching

In a terminal function body, `match value` evaluates a nominal enum
expression once and dispatches to exactly one case. Each member must occur
exactly once; order is arbitrary. Case bodies are indented by four spaces
more than their headers and return the surrounding function's declared type.
Payload projections still perform runtime active-variant checks.

```insi
fn recover(r: Outcome)
    match r
        case ok(value)
            value
        case err(code)
            code
        case pending
            0
```

The optional single binding has the declared payload type and exists
only in that case body. The compiler reads it only after confirming the active
variant, and rejects bindings on nullary or plain enum variants, duplicate
local names, and references outside the case. A case may also omit a binding
and use an explicit projection.

This syntax also works for plain enums and namespaced enum values. Duplicate,
missing, extra or unknown cases produce E22. A case can contain local
bindings, terminal conditionals or another match; case-local bindings do not
escape. The once-evaluated scrutinee consumes one hidden local slot; an
optional payload binding consumes one additional ordinary local slot. Direct
checked tag loading and immediate comparison keep branch admission bounded.
An invalid runtime tag fails closed. This is terminal matching, not a general
expression initializer; there are no wildcards, guards or nested patterns yet.
`match` is contextual: existing identifiers remain legal,
ordinary `match(...)` calls keep their meaning, and a match scrutinee must
not start with an opening parenthesis.

### Recoverable Result propagation

In `let value = try expression`, the expression must return the same
nominal enum as the enclosing function. Its two variants must be
`ok(T)` and `err(E)` (either order), both payload-bearing. On success,
the continuation receives the declared payload type. On error, the
original enum value is returned immediately, without constructing a new
value, and the continuation does not execute. The expression is evaluated
once, and both the hidden scrutinee and the binding count against the
ordinary local-slot budget. This is not runtime exception handling.

The contextual spelling is followed by a space and a non-parenthesized
expression. Existing calls such as `try(n)` and local identifiers named
`try` retain their ordinary meaning. Incompatible result types are
rejected before executable output. See the module guide for examples.

### Scoped temporary arena

The optional `scoped` suffix on a function header declares a nonescaping
temporary arena lifetime. The portable compiler saves the vector arena
cursor on entry and restores it on every successful terminal return.
Allocations made by this function and its callees can be reused immediately
after the return; the caller's earlier immutable values are preserved.

```insi
fn temporary(n) -> int scoped
    let values = for i in 0..256
        n + i
    at(values, 255)

fn main(n)
    for i in 0..2000 with total = 0
        total + temporary(i)
```

Without an origin parameter, only integer, boolean and plain (non-payload)
enum return types are permitted. Views, structs and payload enum results
require the explicit borrowed result form below. The existing exact type rules prevent storing a view or nominal pointer in
integer scratch slots or passing one as an integer argument. Scoped
functions may consume borrowed immutable parameters and call functions that
return arena values, but newly allocated values must not escape as results. The hidden cursor counts against the 15-local budget. Normal
recursive calls and terminal branches retain the same rule. The cursor is
restored without clearing the whole arena; every reused vector initializes
its length and lanes before it becomes a value. Runtime failure still aborts.

The extended server profiles also support `scoped`, with a stricter call
contract: every user function called from a scoped body must itself be
previously declared scoped (or the current recursive function). All server
extensions are rejected inside scoped bodies, including shared tensor
mapping, numeric kernels and worker creation. Ordinary unscoped functions
keep invocation-wide allocation and access to those extensions. The
restriction applies transitively, including calls in argument expressions. This is not a general borrow checker, arbitrary
deallocation, mutable borrowing, or cross-thread transfer guarantee.

### Borrowed results from a scoped function

An explicit origin parameter permits returning caller-owned immutable data
while reclaiming temporary arena allocations:

```insi
fn preserve(values: [int], n) -> [int] scoped values
    let temporary = for i in 0..256
        n + i
    values
```

The origin and result must both be reference-bearing types (byte/int views,
structs or payload enums). The exact result type is still enforced. A return
may be an immutable alias or a field/payload path rooted in the declared
parameter:

```insi
struct Point
    x: int
struct Box
    point: Point
fn extract(box: Box) -> Point scoped box
    let alias = box.point
    let scratch = [1,2,3]
    alias
```

Terminal conditionals and exhaustive matches check every successful path;
a payload binding of a proven match scrutinee retains its origin. A call
to a declared scoped function can also establish provenance, but only when
the argument corresponding to that function's origin parameter is proven:

```insi
fn choose(other: Point, owned: Point) -> Point scoped owned
    owned
fn keep(point: Point) -> Point scoped point
    choose(Point(0), point)
```

A checked byte subview also preserves the declared caller origin when its
first argument is proven:

```insi
fn subview(data: [byte], left, count) -> [byte] scoped data
    slice(data, left, count)
```

The slice retains its existing checked bounds and never allocates or
extends the parent view. Only the first argument carries a reference
proof; the scalar offset and count cannot establish one. Nested slices
and caller-rooted aliases preserve that proof. A slice of an unrelated
parameter, fresh literal, unproven input view or grouped expression does
not establish provenance.

The compiler checks the called function's exact argument and result types,
and verifies its scoped origin on every terminal path. Nested calls,
including checked recursion, propagate only the selected argument's origin.
Calls to unscoped functions, fresh vectors or records, unrelated parameters,
grouped expressions and other unproven expressions cannot establish provenance. Terminal vector
loops and `try` propagation remain rejected. A failure may still abort.
An enum-name/local-name collision in dot syntax is conservatively rejected
as an origin path because enum construction takes precedence.

This compile-time proof introduces no runtime copies, ownership transfer,
mutable borrowing, cross-thread transfer or general lifetime inference.
Server scoped calls enforce the additional transitive extension restriction
above; their caller-owned immutable result contract is unchanged. This is
not a general effect system or a promise of thread safety.

See [core compiler internals](core-layout.md) for the provenance metadata
and source parser invariants.

### Local vector moves

Transfer an untouched, freshly allocated integer vector to another local:

```insi
fn score(n) -> int scoped
    let original = [n, n + 1]
    let owned = move original
    at(owned, 1)
```

The compiler permits a move only from a local created directly by an array
literal, vector loop, a prior move, or a direct call to a verified owned-vector function. After transfer, the previous name is
consumed: using it or moving it again is a compile-time E23 error.
A bare owned local passed directly to `len` or as the first argument of
`at` remains eligible after the scalar observation. A direct first argument of a verified borrow function
also preserves eligibility. A normal reference to a
fresh vector, including grouped arguments or user-defined calls, relinquishes
eligibility conservatively; aliased values, parameters, ordinary function
results, and grouped expressions cannot establish ownership. Move is
contextual syntax in a function binding, not a reserved name. Terminal
`if`/`else` and exhaustive `match` alternatives can independently consume
the same pre-branch owned local, provided it was not already consumed or
aliased when entering the alternatives. The compiler checks the condition
or scrutinee first, snapshots the ownership state of visible locals, and
restores that state for each mutually exclusive sibling. This is not an
ownership merge for nonterminal control flow. Mutable/vector-element updates
and loop-expression moves are not supported.
No runtime copy or individual allocator release occurs on a move, and the
existing scoped arena/borrowed-return contract still applies. This is a
bounded affine local-binding rule, not a general borrow checker.


### Explicit owned-vector results

An ordinary vector result is not an ownership guarantee. A function with
the contextual `owned` suffix can explicitly promise an unaliased,
freshly allocated integer-vector result:

```insi
fn make(n) -> [int] owned
    [n, n + 1]

fn score(n)
    let values = make(n)
    let owned = move values
    at(owned, 1)
```

Every successful terminal branch must return a direct array literal, a
vector-producing loop, a bare state-2 local, or a direct call to a function
whose owned-result contract was already verified. Parameters, aliases,
grouped expressions and unverified ordinary calls are rejected as ownership
proofs. A failing branch returns no vector. Recursive or forward calls
cannot themselves establish a verified result contract. The suffix is valid
only for integer-vector results and is mutually exclusive with `scoped`.
A direct binding from a verified call allows a later checked move without
copying. The name `owned` remains available as a local or function name.

This contract is independent of scoped caller-origin provenance: it cannot
return a borrowed argument, confer scoped call permission, or prevent the
existing arena lifetime rules. It is not a general borrow checker, escape
analysis, or individual deallocation guarantee.

### Verified read-only vector borrows

A scalar function can promise to observe, but never alias or return, its
first integer-vector parameter by adding the contextual `borrow` suffix:

```insi
fn score(values: [int], i) -> int borrow
    at(values, i)

fn main(n)
    let a = [65, 66]
    let observed = score(a, 1)
    let b = move a
    at(b, 0) + observed
```

A function may instead explicitly name the parameter with `borrow from`:

```insi
fn score(i, values: [int]) -> int borrow from values
    at(values,i)
```

All uses of each selected parameter must be direct first arguments to
`len` or `at`, or a selected argument of a previously verified borrow
function. This applies to all branches, match arms and loop operands.
Grouping, aliasing, moving, passing it elsewhere or relying upon a
recursive/forward contract is rejected. The declaration is fully checked
before other functions can use its proof. Only a bare caller local in a
selected argument retains its ownership. Other arguments are evaluated
normally and can invalidate that same vector's ownership before or after
the selected argument. The names `borrow`, `from` and `scoped` remain
available as ordinary names where they are not contextual qualifiers.

Each selected parameter must be `[int]` and the result must be `int`,
`bool` or a payload-free nominal enum. The latter is represented by a
scalar tag and can express a typed classification without returning an
alias. An enum containing any payload variant, even a scalar payload,
remains prohibited because its representation is an arena reference.
A Boolean predicate can therefore inspect a caller-owned vector without
losing ownership eligibility or using an integer surrogate. Its ordinary
Boolean return type is checked in every terminal branch, and all read-only
observation rules are identical to those for an integer result.
`borrow` without `from` still selects the first parameter. An explicit
comma-separated list selects two or more distinct parameter names (up
to eight), without changing either single-parameter spelling:

```insi
fn dot(left: [int], right: [int], i) -> int borrow from left,right
    at(left,i)*at(right,i)
```

Both selected arguments must satisfy the same read-only proof on every
body path. Two fresh vectors, or a single vector passed to multiple verified
selected positions, remain eligible for later checked moves. Any ordinary
argument that refers to the same local invalidates eligibility as before,
irrespective of argument order. Duplicate names, unknown names and selected
nonvector parameters are rejected. The suffix is mutually exclusive with `owned`. A plain `borrow` declaration does not grant
scoped server-call permission, caller-origin results, mutable access, general
lifetime inference, or individual arena reclamation.

The optional exact spellings `borrow scoped` and `borrow from values scoped`
(including explicit comma-separated lists) combine the selected read-only vector contract with the temporary-arena
contract:

```insi
fn score(values: [int], n) -> int borrow scoped
    let scratch = for i in 0..256
        n+i
    at(values,0)+at(scratch,255)
```

The selected parameter remains subject to every checked observation restriction;
there is no mutable borrowing, new alias, or returned reference. The function
may reclaim its own temporary allocations at a successful integer, Boolean or payload-free enum return,
including repeated calls, and the caller's earlier vector remains eligible
for a checked move. The hidden cursor consumes one local as for ordinary
scoped functions. Server builds enforce the existing scoped restrictions on
all callees and extensions. Both flags are independent; the read-only proof
is published only after the complete body has passed checks. Recursive or
forward use of the borrowed parameter cannot establish that proof. The
spelling does not change `scoped origin` syntax or make an ordinary
`borrow` function scoped.

### Nominal scalar-field structs (flat source)

```insi
enum State
    idle
    active

struct Point
    x: int
    y: int
    state: State

fn make(x, y) -> Point
    Point(x, y, State.active)

fn main(n)
    let point = make(30, 35)
    point.x + point.y
```

A struct declaration defines one immutable, nominal type. A constructor has
the same name and requires exactly its declared fields, in order and with
the declared types. Inferred local types, parameters and results preserve
the nominal type. Use `point.x` or `make(1, 2).x` for checked field access.
Different structs do not interchange even if they have the same field
layout. Field names must be unique within each declaration; distinct
structs and enums share one type/declaration namespace.

The flat compiler accepts up to 28 structs, each with 1–8 fields. A field
must be an `int`, `bool`, or already declared nominal type (enum or struct).
Views, self or forward references, methods, mutation, implicit or inverse
casts, generic parameters and struct equality are not supported.
Nested immutable references share the same bounded per-invocation arena;
chained field and checked variant projections preserve each declared type.
There is no recursive type layout, pointer cast or mutable alias. A struct value is represented by a
checked immutable record in the existing invocation allocation arena.
Typed field reads use the checked array-access path; the value cannot
be passed to untyped integer, byte-view or array operations, nor cast to
an integer or boolean. Copying a typed local preserves its record
reference without exposing mutable access. Allocation exhaustion fails
before buffered stdout is published. This is a bounded record model, not
a general ownership or lifetime system. Struct declarations currently
use flat source or the [namespace resolver](modules/README.md#namespaced-scalar-field-structs).

Portable scalar folds accept `0 <= lo <= hi <= 65536`. A fold can
visit a full input buffer using only three local slots.

```insi
fn lines(data: [byte])
    for i in 0..len(data) with count = 0
        count + (at(data, i) == 10)
```

The portable upper bound for vector-producing loops stays at 256.
The server profile retains its larger bounds and 256-element vector limit.
The optional [record generator](records/README.md) turns a schema into
checked accessors before compilation. See the
[general language tests](tests/general.insi) for boundary cases.

## Source contract

- Supply one file or concatenated files on stdin, up to 65,536 bytes.
  Use LF or CRLF and four spaces per block. A final newline is optional.
  Blank lines and `//` comments are allowed. Identifiers use ASCII letters,
  digits and underscores, begin with a letter or underscore and contain
  at most 48 bytes.
- Declare up to 512 top-level functions or enums, including exactly one `fn main(n)` taking
  a scalar and returning a scalar. The parameter name can vary. Each
  function takes 1–8 parameters. Scalars are signed 64-bit integers.
  Use `data: [byte]` or `values: [int]` for an immutable view. A result
  defaults to a signed integer. The modular compiler accepts explicit `: int` and `-> int`, and `: bool` or `-> bool`. Use `-> [int]`, `-> [byte]` or `-> text` for
  views. A declared enum name is valid as a parameter or result type. Text is a byte view. Declare any view-, boolean- or enum-returning function before
  its first use. Integer-returning calls allow forward references and mutual recursion.
- Bind a value with `let`. A block ends with an expression, a loop,
  `fail "message"`, or `if` and a mandatory `else` with nested blocks.
  Both arms are checked. Only the selected arm runs. Zero means false.
  A local cannot shadow an active name. At most 15 local slots are
  available along one path, excluding parameters. A loop needs three
  available slots. Function bodies begin at indentation 4 and nested
  conditional bodies can reach indentation 96.
- Decimal literals have at most 19 digits with an optional leading minus.
  Arithmetic checks overflow, division by zero and signed minimum divided
  by −1. Division truncates toward zero. Precedence from tightest to
  loosest is parentheses and calls, `* /`, `+ -`, then
  `== != < <= > >=`. Binary operators associate left to right.
  Comparisons produce 0 or 1. Operands and arguments execute left to right.
  Parser nesting must stay below 48 with at most 128 infix steps per level.
- Double-quoted literals contain up to 96 printable ASCII bytes. A backslash
  is literal. There are no escapes. A failure message must be nonempty.
  Use input views for arbitrary binary or UTF-8 data.
- Array literals such as `[3, 4]` have 1–256 scalar elements. A loop
  `for i in lo..hi` produces a nonempty integer vector. Add
  `with total = initial` for a scalar fold which permits an empty range.
  The indented loop body is one scalar expression. Bounds are evaluated
  once and must satisfy `0 <= lo <= hi <= 256`. The upper bound is
  exclusive. A loop may be a final result or initialize a local.
- The compiler emits every declaration. There are no imports, dynamic
  calls, automatic module discovery, floating-point operations, matrix
  intrinsics or platform APIs for files or networking in this dialect.

## Native primitives

| Expression | Meaning |
| --- | --- |
| `read(i)` | Read an input byte as 0–255. |
| `bytes(start, count)` | Take a checked view of the original input. Empty slices are valid, including at EOF. |
| `slice(data, start, count)` | Modular only. Borrow a subview of any byte view, including literals and slices. Requires nonnegative offsets and counts within the parent. |
| `find8(data, start, end, byte)` | Modular only. Return the first matching index relative to data in [start, end), or end if absent or the needle is outside 0–255. Requires 0 ≤ start ≤ end ≤ len(data). |
| `span8(data, start, end, low, high)` | Modular only. Return the first index in [start, end) whose byte is outside the inclusive interval [low, high], or end. Requires 0 ≤ start ≤ end ≤ len(data) and 0 ≤ low ≤ high ≤ 255. |
| `same8(a, b, fold)` | Modular only. Compare two byte views. Return 1 on equality and 0 otherwise. Any nonzero fold makes ASCII A–Z equal to a–z. All other bytes compare exactly. |
| `copy8(pos, data)` | Modular only. Copy the view into the output buffer and return pos + len(data). Check 0 ≤ pos ≤ pos + len(data) ≤ 1,048,576 before writing. |
| `sum8(data)` | Modular only. Sum unsigned bytes into a signed 64-bit scalar. An empty view returns 0. |
| `len(view)` | Return the number of bytes or integer elements. |
| `at(view, i)` | Read one element at a zero-based index. |
| `dot8(left, right)` | Modular compiler only. Sum signed 8-bit pairwise products of two equal-length byte views. Empty views give zero. A mismatch fails at runtime. |
| `get(i)`, `put(i, value)` | Read or set a zero-initialized scalar scratch slot. The setter returns the stored value. |
| `send(i, byte)` | Store and return a byte in the output buffer. |
| `error(count)` | Attempt to send the output prefix to stderr and exit with status 2. |

These byte operations allocate no vectors. Use `slice` for a subrange.
For example, `span8("123x", 0, 4, 48, 57)` returns 3, and
`copy8(copy8(0, "id="), "42")` writes five bytes. `same8` may stop on the
first mismatch and is unsuitable for comparing secrets.

`main` returns the length of the stdout prefix, from 0 to 1,048,576.
The buffer starts at zero and permits overwrites. On a successful return,
the program drains that prefix and exits with status 0. The reader and
stdout writer retry interrupted operations and handle short transfers.
A failed OS write can leave a partial stream. A closed pipe can signal
the process.

A compiler diagnostic reports a code and the zero-based byte offset of
the parser cursor or unresolved call. `fail` writes a message and LF to
stderr. Runtime checks, including exhausted space and arithmetic errors,
can exit with status 2 silently. They run before the stdout drain.
There is no language-level recovery or OS sandbox.

## How the compiler works

The single-file compiler scans the original bytes, emits instructions as it parses
and returns the executable length. It keeps source offsets for names
and compares whole identifiers. It retains no syntax tree. Compiler
scratch slots are separate from the address space of a compiled program.

| Slot | Contents |
| --- | --- |
| 0–9 | Input length, cursor, output position, symbol end, patch end, entry address, parameter count, active name count, spare, result kind |
| 16–38, 48–70 | Name offsets and kinds for parameters and locals |
| 128–1663 | Three slots per function for name, signature and executable offset |
| 1664–1919 | Symbol hash buckets |
| 1920–2047 | Extension names and packed arity/address |
| 2688–4222 | Result kinds and bucket links at symbol offset plus 2,560 and 2,561 |
| 4299 | Enum count |
| 4300–5323 | 32 enum records of 32 words (type, member count, member source offsets) |
| 5324–5355 | Payload flags for 32 enum types |
| 5356–6315 | Per-member payload kind plus one (zero means nullary) |
| 6316 | Struct count |
| 6317–6848 | 28 struct records of 19 words: name, field count, signature, field name/kind pairs |
| 6900–47999 | 41,100 packed unresolved call fixups |
| 48000–65535 | Reserved for WASI literal spans |

The modular frontend uses slot 8 for its extension count. Slots 1664–1919
hold symbol buckets, 2688–4222 hold result kinds and bucket links, and
1920–2047 hold up to 64 primitive names and packed arity/address records.
It packs each unresolved call into a single slot starting at 6900 and rejects overflow before it could overlap the WASI literal pool. The compiler retains its existing 65,536 scratch slots; the wider type metadata reduces the fixup admission bound from 42,900 to 41,100 slots.

The low 48 bits of a modular signature encode up to eight six-bit argument kinds.
The high bits encode arity. Kind 0 means integer, 1 means byte view,
2 means integer view, 3 means boolean and 4 through 35 identify declared enum types, and 36 through 63 identify declared struct types. A forward call creates an integer symbol and records
its signature. The definition must agree. After parsing all functions,
`resolve` divides the call table into halves recursively and patches each
call. Finally `elf` and `startup` write the header and entry code.

The [modular frontend](core.insi) links each symbol to the next in
its bucket at its slot plus 2,561 and patches known calls immediately.
Native backends cache the code offsets of `dot8` and `find8` in
compiler slots 10 and 11. On x64, slots 12 and 13 track the end
and operand of a load that can be fused with an adjacent push. Slots
72–75 on x64 and 12–15 on ARM64 cache the other four byte helpers.
Native backends use slot 80 for parameter cleanup. WASI caches helper
ordinals in 81 and 83–86 and queues pending bodies in 82.
Literal decimal scratch indices of up to five digits within 0–65535
use direct loads and stores on all targets. Other operands use the usual
checked call path.
These compiler choices consume no scratch slots in the user's program. See
[the measurements](performance.md) for the impact on self-compilation.

## Linux x86-64 target

All instruction encodings are little-endian numbers in InsiLang source.
The executable has a fixed base of `0x400000`, two loadable segments,
a non-executable stack and no dynamic loader or imported symbols.
These offsets are relative to the start of the executable. The runtime
uses Linux read, write and exit system calls.

| File offset | Code or data |
| ---: | --- |
| 0–255 | ELF64 file header, three program headers and padding |
| 256 | Read to EOF, check size, call the entry thunk, validate and drain stdout, exit |
| 384 | Exit with status 2 |
| 400, 418, 448 | Checked `read`, `get` and `put` |
| 480, 528, 551 | Checked `send`, `error` and shared stderr write |
| 576 | Set the stack floor, call counter and vector cursor, then jump to `main` |
| 601 onward | Emitted functions in declaration order, including inline literals |

Portable Linux x64 lowers a validated direct `read(i)` to its same
unsigned input-length guard and byte load inline. The argument is still
evaluated once and checked by the original signature rules; invalid
indices take the ordinary failure path, with no buffered output. The
Windows and extended native runtime helpers retain their existing ABI.
On that same portable Linux target, an adjacent pair of simple immutable
scalar operands may use direct register, immediate or frame-memory add,
subtract or multiply instructions instead of an intermediate stack push.
All operations retain the signed overflow guard; no call, branch, or
side-effecting expression is crossed by this local rewrite.

On portable Linux x64, an exactly adjacent integer literal divisor
from 3 through 127 allows a shorter signed division or remainder
sequence. This divisor is neither zero nor minus one. The original
left operand is evaluated once and popped normally; signed division
retains truncation towards zero, including the minimum signed dividend.
The emitted instruction sequence is shorter than the ordinary checked
path and adds neither a stack temporary nor runtime allocation. Other
divisors keep the original checked path.

R12 holds input size. R13 marks a stack floor 1 MiB below the initial
entry thunk's stack pointer. R14D starts at 67,108,864, decrements on
each generated function entry and rejects zero. R15 advances through
the vector arena. Each function starts with 22 bytes of stack and counter
checks and frame setup. The caller pushes arguments left to right.
The modular x64 backend uses `ret n` for internal calls. Callers still
clean up arguments for the first declaration, `main` and external routines.
The ARM64 backend uses post-indexed frame restoration for internal calls,
preserving the adapter convention for the first declaration.
RBP anchors parameters above the frame and
locals below. RAX holds a result. The stack check occurs at function
entry only. The OS stack limit must also accommodate frame temporaries.
The call counter does not measure instructions or wall time.

| Virtual range, end exclusive | Use |
| --- | --- |
| `0x400000` to end of file mapping | Readable executable code and literal bytes |
| `0x600000–0x620000` | Input, one extra byte to detect oversize input, reserved space |
| `0x620000–0x6a0000` | 65,536 eight-byte scratch slots |
| `0x6a0000–0x700000` | 384 KiB vector arena including length words |
| `0x700000–0x800000` | 1 MiB output |

The writable segment reserves 2 MiB of zero-initialized virtual memory.
It occupies no bytes in the ELF file. Resident memory depends on touched
pages, code and stack. A byte view packs an address in its upper 32 bits
and a length in its lower 32 bits. An integer view points to a length
word followed by eight-byte lanes. Unscoped vectors live until invocation exit and
share 49,152 words including headers. Repeated allocations consume that
fixed capacity. Scalar operations cannot turn integers into views.

## Linux x86-64 process arguments

The portable Linux x86-64 compiler supports three scalar, read-only calls:

| Call | Contract |
| --- | --- |
| `argc(0)` | Number of actual process arguments, including argument zero. The explicit operand must be zero. At most 128 arguments. |
| `arglen(i)` | Length in bytes of argument `i` (zero-based), excluding its NUL terminator. Maximum 4,096 bytes. |
| `argchr(i, j)` | Unsigned byte value (0–255) at byte index `j` of argument `i`. Both indices must be within their respective lengths. |

Empty arguments are permitted; there is no valid byte index into an empty
argument. Arguments are raw OS bytes, not guaranteed UTF-8. A NUL byte
terminates an argument and cannot be passed as part of a Linux process
argument. Invalid calls, oversized counts and accessed oversized strings
fail with status 2 and withhold buffered stdout. Standard input and its
existing 65,536-byte limit are unchanged. These operations neither inspect
the environment nor open files or invoke programs.

Only binaries that actually reference an argument primitive receive the
additional entry shim. It records the kernel-provided initial stack
pointer in the reserved input padding at 0x61fff8 (outside stdin, public
scratch, vectors and output). Bounded argument access validates the index
before consulting that stack, scans only the selected NUL-terminated
string through at most 4,097 bytes, and never returns an address or a
reference. An argument-free program keeps its existing entry and binary
layout.

Linux x86-64 and the portable [WASI backend](targets/wasm.md#process-arguments)
now support these calls. WASI validates the whole admitted argument vector
before stdin, with demand-grown isolated argument storage; native checks
accessed strings on demand. Other native targets still reject these calls.
Argument-free WASI modules retain their existing import and function-index
layout.

The initial stack address is not an ordinary scalar slot. The input
reader can touch only 0x600000 through the oversize-detection byte
0x610000; byte views are bounded by the admitted input length. Read,
slice, at, find8, span8, same8, sum8 and dot8 operate on admitted views or
read-only literal storage. Scratch indices are checked before multiplying
by eight (get/put, including constant-index lowering); vectors and
nominal records allocate in 0x6a0000..0x700000. The send, copy8, and error
operations are confined to the separate 0x700000..0x800000 output buffer.
Integer values cannot construct byte or vector views. None of these
primitives can address the reserved pointer; server/embedded native
extensions are not enabled by this portable target. The kernel-provided
argument addresses remain on the initial stack above the generated call
frames. The scan reads one byte at a time, tests for NUL before advancing,
and fails instead of proceeding beyond byte offset 4096. Argchr then checks
its requested index against the measured string length before reading.

On Linux x86-64, the existing direct source test gate
`bash compiler/server/test-source VERIFIED_HOST_COMPILER` builds the new
portable emitter, runs the actual argument and guest-memory conformance
programs, compiles refusal cases for every other portable target, and
compares one argument-free program against pre-feature binary checksums
for all seven targets. This is source-level verification; the other
targets' emitted objects are not executed by this Linux gate.

## Conservative scalar leaf selection

Portable Linux x64 may replace a fully validated terminal conditional
with a single selected scalar operand and an otherwise identical checked
arithmetic tree. The bounded recognizer accepts a signed comparison of
immutable integer parameters and decimal literals from -256 through 255, two terminal
arms with up to three immutable operands and the same arithmetic operators,
and exactly one differing operand. It silently retains the ordinary
emitted body for everything outside that subset. No speculative arithmetic
is performed: the comparison and conditional move select an immutable
value before evaluating the shared tree, with the original precedence and
every signed overflow check intact. The original function entry, actual
call and return, frame, stack floor and call-fuel decrement are retained.
No extra memory or runtime allocations are introduced. Other portable
targets continue their ordinary lowering.

A second portable Linux x64 lowering may inline an earlier fully checked
internal scalar selection body. A fixed sixteen-entry compiler-only cache
stores its descriptor; calls outside that cache or before the declaration
keep the ordinary call. The caller still evaluates and pushes every
argument in order. At the inline site the generated check compares the
virtual call-entry stack pointer (current RSP minus the return-address
width) to the original stack floor, then charges the original logical
call budget exactly once. The original callee's checked arithmetic is
lowered against a stable snapshot of the argument stack; only caller-save
registers are used. Argument cleanup is exactly the original RET width.
Forward, recursive, external, first-function and unsupported calls retain
their ordinary ABI and emitted path. A full optimizer cache never rejects
a source program or changes resource limits.

For the narrow two-scalar case, an exactly adjacent computed-value push
and fused immutable immediate or local push may be replaced by two
caller-save registers. The existing push tracker proves the second load
was rewound, so the first computed value still occupies RAX. The virtual
stack check includes both omitted argument entries and the omitted
return address; it still charges the same one logical call. There is no
argument cleanup because no physical argument entries were written.
Nonadjacent or differently produced arguments keep the ordinary stack
path. The pair is admissible only while both its exact end marker and
the ordinary last-push marker match the output cursor. Any rewind that
invalidates the ordinary marker therefore invalidates the pair as well.

Within that verified pair-inline path, a checked scalar tree in which
every nonselected used operand is one of the original immutable parameters
can use the parameter registers directly. Signed comparisons select the
same literal or parameter through a conditional move; arithmetic keeps
source precedence, operand order and every signed overflow guard. This
avoids temporary arithmetic pushes and pops without changing the logical
call charge, entry stack bound or checked argument evaluation. More general
trees and all unsupported forms keep their existing emitted path.
