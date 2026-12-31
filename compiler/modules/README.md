# Namespaced modules (build-time)

Split a portable program into named modules. For positional builds, put dependencies
before the modules that use them and end with `module app`. For a package manifest,
the build driver computes a stable dependency order from explicit `use` directives.
Keep `main` private. Imports resolve at build
time without a registry, filesystem discovery, or runtime lookup.

```insi
module number
fn double(n)
    n * 2
export fn score(n)
    double(n) + 1

module app
use number
fn main(n)
    let written = send(0, number.score(n))
    1
```

`fn` is private. `export fn` exposes one function. A caller must declare its
**direct** dependency with `use` and call `module.function(...)`; imports are
not transitive. Bare user calls resolve only in the current module. A module
may have a local function with the same name as another module's function.
Package dependency planning uses only the manifest's snapshotted source bytes.
It rejects missing or duplicate dependencies, self imports, imports of the
entry module and cycles before publication. Independent modules keep their
manifest-relative order wherever dependencies permit; already valid source
orders are unchanged. Locks still bind the original manifest order and
source bytes, and diagnostics refer to the original files after ordering.
This is a bounded build graph, not independent native object compilation
or a package registry.

For a read-only explanation of a local package's direct dependencies and
stable topological build order, use [the dependency report](../../tools/dependencies/README.md). It reuses the package parser and graph
planner without compiling or executing the package body; reports are
available as text or JSON.

Calls to the current module use the bare name. Portable built-ins keep their
normal meaning and cannot be redefined. The resolver does not modify strings
or trailing comments. Whole-line comments and blank lines are omitted.

## Namespaced enums

An `enum` belongs to the module declaring it. Use `export enum` to expose
its type and members; a direct importer writes `module.Type` in annotations
and `module.Type.member` in expressions. Inside the defining module, write
the bare type and `Type.member`. Exported functions cannot expose a private
local enum in their parameter or return types. Types from different modules
remain nominally distinct even if named identically with identical members.

```insi
module light
export enum State
    off
    on
export fn choose(active: bool) -> State
    if active
        State.on
    else
        State.off

module app
use light
fn identity(s: light.State) -> light.State
    s
fn main(n)
    if identity(light.choose(true)) == light.State.on
        let written = send(0, 65)
        1
    else
        fail "Unexpected light state."
```

Build the complete [example](../../examples/modules/enums) with
`compiler/modules/build -o light examples/modules/enums/{light,app}.insi`.
The program prints `A`. All imports must be explicit and direct; an exported
enum cannot be reached through an intermediate importer. Enum and function
names share the declaration namespace inside a module, and the resolver
rejects duplicate declarations. Place enums before functions using them
because the flat compiler resolves named types in declaration order.
The resolver emits mangled type names as well as function names; members are
not separately mangled. The underlying compiler checks member validity,
type identity and the 30-member limit. Terminal exhaustive enum matching is
supported, including a single scoped typed payload binding per case.
Bounded scalar generic types are described below; nested destructuring patterns are not supported.

### Scalar payloads across modules

A variant can carry one integer, boolean or previously declared nominal type:
`ok(int)`, `ready(bool)` or `err(status.Code)`. Construct it as
`Outcome.ok(n)` locally or `result.Outcome.ok(n)` through an explicit
direct import. Retrieve the tag through `int(value)` and the checked payload
through `value.ok`. The native compiler rejects incompatible arguments and
traps before buffered output drains if the active variant differs.

An exported enum cannot expose a private local payload type, and an imported
payload type must be exported by a directly imported module. Previously declared payload enums and structs can be nested across direct
imports. Recursive or forward type references and views remain unsupported. If a
local enum constructor name collides with a directly imported callable, the
resolver rejects the ambiguous call rather than silently choosing a target.
Build the [example](../../examples/modules/payloads) with
`compiler/modules/build -o outcome examples/modules/payloads/{status,result,app}.insi`.
It prints `A`.

## Scalar generic nominal types

The module build driver specializes generic enum and struct declarations at
build time, before namespace and native type checking. A declaration has
one parameter `[T]` or two parameters `[T,E]`. The default type arguments
are `int` and `bool`; explicitly declared local nominal instances are described
below. Spell arguments with no space before the
opening bracket. Each concrete specialization is nominally distinct.

```insi
module types
export enum Option[T]
    some(T)
    none

export enum Result[T,E]
    ok(T)
    err(E)

export struct Pair[T,E]
    left: T
    right: E

module app
use types
fn value(r: types.Result[int,bool])
    match r
        case ok(n)
            n
        case err(active)
            int(active)
fn main(n)
    let p = types.Pair[int,bool](65,true)
    let sent = send(0,value(types.Result[int,bool].ok(p.left)))
    1
```

Each template produces two or four concrete scalar declarations. There is no runtime
lookup or erasure; the existing native type checker enforces construction,
arguments, return types, visibility, exhaustive matching and checked
projection. Explicit type arguments are mandatory. Different argument lists
do not convert implicitly. Normal declarations and different arities are
distinct; duplicate declarations of the same specialization are rejected.

Use [option.Option](option.insi) and [typed_result.Result](typed_result.insi)
for reusable scalar options and results. Include those source files before
the importing app. The [complete example](../../examples/modules/generics)
also shows user-defined generic enum and struct declarations:

```bash
compiler/modules/build -o generic examples/modules/generics/{types,app}.insi
./generic
```

It prints `A`. The same source builds for WASI. Arbitrary type arguments,
recursive generic instantiation, inference and generic constraints are not
supported by this contract. The existing integer-result module remains
available and unchanged. Use `option.is_some[T]` and
`option.value_or[T]` to inspect or recover an option and
`typed_result.is_ok[T,E]` and `typed_result.value_or[T,E]` for a result,
with concrete scalar type arguments at each call.

Generic declaration names are limited to 37 bytes. Template expansion is
bounded to 32 concrete enums and 28 concrete structs, and the regular
32-enum, 28-struct and 64 KiB source/output limits still apply. The internal
prefix `__IG` is reserved; directly spelling a generated name in source
fails before namespace lowering. A concrete specialized name cannot be declared directly or replace a
variable, pattern binder or module directive. Generic type
arguments can appear at constructor/member references and type positions.
For source-mapping purposes the pass preserves literal and comment bytes
and records the original line for each emitted specialization.

## Scalar generic functions

Use explicit `[T]` or `[T,E]` on a function declaration and concrete
`[int]`, `[bool]` or two scalar arguments at call sites.

```insi
export fn identity[T](value: T) -> T
    value

export fn choose[T](pick: bool, a: T, b: T) -> T
    if pick
        identity[T](a)
    else
        identity[T](b)
```

A generic function may call another generic function with concrete type
arguments or its own type parameters, and may construct or annotate a
generic nominal type in the same manner. Declare typed callees and types
before use, following ordinary compiler rules. Imported calls require a
direct import and an exported declaration. Type parameter names are reserved
inside the function template and may be used only in type annotations or
explicit type argument lists; they cannot bind ordinary values. The
specializer checks all two or four instances eagerly, so the body must be
valid for each allowed scalar combination. For example, arithmetic that
requires an integer cannot be applied to an unconstrained `T`.

All generated instances are checked as concrete functions by the existing
native compiler, with no runtime type dispatch or conversions. The existing
256-function and 64 KiB source limits apply to the specialized program.
The [example](../../examples/modules/generic_functions) includes recursive
functions, cross-instantiation calls and generic recovery through a match:

```bash
compiler/modules/build -o generic-fn examples/modules/generic_functions/{lib,app}.insi
./generic-fn
```

It prints `A`. No inference, general type constraints, arbitrary type
arguments or higher-order generic parameters are implemented here.

### Explicit local nominal specialization

A private enum, struct, or function template with one or two parameters can also be
instantiated with previously declared local nominal types using a top-level `specialize`
directive. Declare the concrete type and template first, then specialize
before referring to the instance. No extra scalar instances are introduced
by this directive. For a two-parameter template, either or both arguments
may be nominal: `specialize Result[Point,int]` or
`specialize Result[Point,Failure]`. Explicit scalar-only instances are rejected
because the scalar variants already exist.

```insi
module app
struct Point
    x: int
enum Option[T]
    some(T)
    none
specialize Option[Point]
fn identity[T](v: T) -> T
    v
specialize identity[Point]
fn main(n)
    let p = Option[Point].some(identity[Point](Point(65)))
    let sent = send(0,p.some.x)
    1
```

Each explicit instance is private to its declaring module, checked
independently from scalar instances and from other nominal arguments. It
consumes one of the existing 32 enum, 28 struct, or 256 function slots.
Nominal values use the same immutable arena as other native types.
A specialized function can call itself or another already specialized local
function with its concrete type arguments, including generic results. The build rejects duplicates,
unknown or forward types, inaccessible qualified arguments, generated identifiers, and
incorrect argument arity or scalar-only duplication. Exporting the specialized type in a
public signature is not supported. Scalar generic functions and exported
scalar templates retain their previous behavior. Function bodies must still
compile for the original scalar variants, and only explicitly admitted nominal
instances are available. Direct imported nominal arguments are described below;
unbounded recursive instantiation and arbitrary type inference remain outside this contract. Native and WASI lower the same
source and source-location map. Run `compiler/modules/test-nominal-generics`
for the conformance fixture and negative cases.

### Composed local nominal specializations

An already declared private local scalar generic enum or struct can itself
be a concrete argument to a private local specialization:

```insi
module app
struct Pair[T,E]
    left: T
    right: E
enum Option[T]
    some(T)
    none
specialize Option[Pair[int,bool]]
fn keep(x: Option[Pair[int,bool]]) -> Option[Pair[int,bool]]
    x
fn main(n)
    let value = keep(Option[Pair[int,bool]].some(Pair[int,bool](65,true)))
    let sent = send(0,value.some.left)
    1
```

Composed arguments work in the explicitly admitted specialization of a
nominal or function template, including mixed arguments such as
`specialize Result[int,Pair[int,bool]]`. Inner scalar combinations use the
existing concrete instance, not another declaration. Argument identity is
nominal and canonical: spaces inside the inner argument list do not make
another instance, while `Pair[int,bool]` and `Pair[bool,int]` are different
types. The normal concrete type checker enforces constructors, function
arguments, projections and all terminal match arms.

The inner template must be a previously declared private local enum or
struct with its exact scalar argument arity; write its name immediately
before `[`. Previously admitted non-scalar local instances and the bounded
nesting rule are described below. Inferred or forward types, and generic
functions used as types, remain unsupported. Direct imported scalar nominal
instances are also described below. The outer private specialization must
still be declared explicitly before use. Neither private concrete instance may be
exported through a public signature. The existing specialization,
declaration and source limits apply unchanged; no new runtime representation
or type erasure is introduced. See `compiler/modules/test-composed-generics`
for native/WASI type and source-map conformance tests.

### Direct imported nominal arguments

A private local template may be explicitly specialized with an already
exported nominal type from a directly imported module, including a concrete
scalar generic enum or struct from that module:

```insi
module models
export struct Point
    x: int
export struct Pair[T,E]
    left: T
    right: E

module app
use models
enum Option[T]
    some(T)
    none
specialize Option[models.Point]
specialize Option[models.Pair[int,bool]]
fn main(n)
    let first = Option[models.Point].some(models.Point(65))
    let pair = models.Pair[int,bool](65,true)
    let second = Option[models.Pair[int,bool]].some(pair)
    let sent = send(0,first.some.x)
    1
```

Use the qualified spelling `module.Type` or `module.Type[int,bool]` with no
space around the dot or before the bracket. The module must already be
declared, directly imported with `use`, and must export that exact nominal
name and arity. Ordinary and scalar generic declarations of the same base
name are distinct. The preprocessor verifies the argument even if a template
does not use it. The module resolver and concrete compiler then enforce
visibility and precise type identity. Identically named types from separate
modules, or different scalar combinations, are not interchangeable. Spaces
inside an inner bracket do not create a different specialization.

The outer specialization still belongs to its declaring module; it is
private, explicitly admitted, ordered, and cannot specialize another
module's template. Private, missing, forward or transitively imported
arguments and function names used as types are refused. Only concrete
scalar instances of imported nominal templates are supported, not imported
non-scalar specializations, unbounded nesting or inference, or runtime type
dispatch. The argument and declaration limits remain
unchanged. See `compiler/modules/test-imported-generic-arguments`.

### Composition of previously admitted nominal instances

A previously admitted private local non-scalar enum or struct instance
can be a concrete argument to another private local template:

```insi
module app
struct Point
    x: int
enum Result[T,E]
    ok(T)
    err(E)
specialize Result[Point,int]
enum Option[T]
    some(T)
    none
specialize Option[Result[Point,int]]
struct Envelope[T]
    value: T
specialize Envelope[Option[Result[Point,int]]]
fn main(n)
    let result = Result[Point,int].ok(Point(65))
    let value = Envelope[Option[Result[Point,int]]](Option[Result[Point,int]].some(result))
    let sent = send(0,value.value.some.ok.x)
    1
```

Each inner non-scalar instance must already have an explicit specialization
in the same module. The checker reuses that exact admitted nominal
identity; repeated spellings or spaces do not create another type, and
distinct argument lists are not interchangeable. An inner instance may
itself use a directly imported exported nominal type. Functions can
specialize with an admitted instance, but a specialized function is never
a nominal argument. A generic function may use a composition such as
`Option[Result[T,E]]` if the needed concrete instances have already been
admitted, including all its eager scalar combinations.

Written type arguments permit at most two inner bracket levels, as in
`Envelope[Option[Result[Point,int]]]`. This is a bounded, ordered
composition rule, not recursive type inference or unrestricted generic
instantiation. No forward or recursive admission is inferred, and the
existing private visibility, concrete type, declaration and source bounds
still apply. No extra inner declaration, runtime type erasure, or new
allocation behavior is introduced. See
`compiler/modules/test-admitted-composition` for native/WASI conformance.

### Recoverable result propagation

Use `let value = try expression` inside a function returning the same exact
nominal enum as the expression. The enum must have exactly two payload
variants named `ok` and `err`, in either declaration order. The expression
runs once. An `err` immediately returns its original enum value and skips the
rest of the function; an `ok` binds its payload with the declared type.

```insi
module app
enum Result[T,E]
    ok(T)
    err(E)
fn double(r: Result[int,int]) -> Result[int,int]
    let value = try r
    Result[int,int].ok(value * 2)
fn main(n)
    match double(Result[int,int].ok(32))
        case ok(v)
            v
        case err(e)
            0
```

The same rule works for explicitly specialized nominal generic functions,
including mixed scalar and nominal payloads. No automatic conversion between
different result types or implicit catching of runtime traps occurs. The
binding consumes two local slots (hidden scrutinee and payload); it can be
used in a function body or terminal branch. The contextual `try` form
requires a space and a non-parenthesized expression; existing `try(...)`
calls and local variables named `try` are unchanged.

A function header may also use the portable `scoped` lifetime suffix
when its concrete result is an integer, boolean, or plain enum. The
[scoped temporary arena contract](../native.md#scoped-temporary-arena)
applies after module lowering; reference-bearing results require a named
same-type origin parameter (for example `-> Point scoped p`) and every
successful path must return that parameter directly.

## Namespaced scalar-field structs

Use `struct` for a private type or `export struct` for an imported type
and its constructor. Call local constructors directly or imported
constructors as `module.Type(...)`. Parameter and result annotations use
the same direct-import rule as enums. Fields are accessed on values:
`point.x` or `geo.create(1,2).x`. The resolver preserves field names;
the flat compiler checks the type, exact constructor signature and field.
Exported struct fields may refer to public local or directly imported
nominal types, but cannot expose a private local type. The existing flat
struct limits and acyclic type-reference rules still apply.

```insi
module geo
export struct Point
    x: int
    y: int

module app
use geo
fn total(p: geo.Point)
    p.x + p.y
fn main(n)
    let p = geo.Point(30,35)
    let written = send(0,total(p))
    1
```

See the [complete example](../../examples/modules/structs) for structs
containing enums and identically named types in separate modules.
Generated identifier prefixes of the form `Mdd_` (two decimal digits)
are reserved in module source, including when whitespace separates a
name from a dot. They are never a way to access a private type. This is
build-time namespace isolation, not a runtime security sandbox. The
module resolver supports nested immutable nominal fields and payloads, not
mutable fields or recursive types.

## Build in one command

On **x86-64 GNU/Linux**, run this from a trusted checkout. It needs Bash, GNU coreutils and awk. No download, manual seed unpacking, intermediate files or target runtime is needed to build.

```sh
compiler/modules/build -o grade compiler/modules/result.insi examples/modules/{grade,app}.insi
printf '\052' | ./grade | od -An -tu1       # 0 45
printf '\176' | ./grade | od -An -tu1       # 7 8
```

To produce WASI Preview 1 instead, use `--target wasi -o grade.wasm` with the same files. For a standalone Linux AArch64 executable, use `--target linux-arm64 -o grade.arm64`:

```sh
compiler/modules/build --target linux-arm64 -o grade.arm64 compiler/modules/result.insi examples/modules/{grade,app}.insi
```

The build runs on the same x86-64 Linux host. It assembles the existing
[portable ARM64 compiler recipe](../targets/arm64.md) from bounded source
snapshots, compiles the InsiLang generator for the host using the verified
x86-64 seed, and emits a static position-independent AArch64 ELF command.
No external assembler, linker, installed cross-toolchain or target runtime
is needed for this compilation. The generated ARM64 command is not
executed by the driver; running it requires a compatible ARM64 Linux host
or independently trusted runtime. This does not produce macOS, iOS,
Android application packages or shared libraries. The WASI target similarly
uses the repository's InsiLang WASI generator and requires a WASI runtime
only for execution. For a macOS ARM64 relocatable Mach-O **object**, use:

```sh
compiler/modules/build --target macos-arm64-object -o grade-mac.o compiler/modules/result.insi examples/modules/{grade,app}.insi
```

The Linux x86-64 host uses the existing verified portable
[macOS object generator](../targets/apple.md) and emits a nonexecutable
`MH_OBJECT` file for Apple Silicon, with the `_insi_run` callable entry
and the `_start` terminal entry. The target is deliberately named
`macos-arm64-object`: it is **not** a linked application. No macOS SDK,
linker, signing identity or target runtime is needed to produce the object.
The object lock/cache covers those deterministic bytes only. Linking is a
separate explicit step on an Apple Silicon Mac with its installed system
SDK and Xcode command-line tools. For a terminal program, transfer the
verified object to that Mac, use a fresh directory and a new output path:

```sh
sdk=$(xcrun --sdk macosx --show-sdk-path)
version=$(xcrun --sdk macosx --show-sdk-version)
test ! -e grade-mac && test ! -L grade-mac
xcrun ld -arch arm64 -platform_version macos 13.0 "$version" \
    -syslibroot "$sdk" -e _start grade-mac.o -lSystem -o grade-mac
```

The linked executable may contain platform-linker metadata and is not part
of the package object's lock or cache. The `_start` terminal runtime uses
experimental direct Darwin syscalls; the [callable entry contract](../targets/apple.md#calling-a-compiled-program)
is separate. Cloud cross-compilation tests verify the object structure and
exact bytes, not macOS link or execution. No iOS, simulator, signing or
application bundle is produced by this target.

For an ordinary Windows x64 console PE32+ executable, use:

```sh
compiler/modules/build --target windows-x64 -o grade.exe compiler/modules/result.insi examples/modules/{grade,app}.insi
```

The same Linux x86-64 driver compiles the existing verified
[portable Windows generator](../targets/windows.md) from snapshotted
InsiLang sources, then writes the PE executable directly. It does not
require Wine, a Windows SDK, an external linker or a target runtime, and
it does not execute the Windows output. The file is mode 600 on the Linux
host and can be transferred to an independently authorized Windows x64
host for native verification. This is the existing bounded console
profile, with its documented fixed-image-base and runtime limitations;
it does not provide a GUI, Windows exception unwinding or a hardened,
stable general Windows application environment. Cross-build inspection
and deterministic PE bytes are not native Windows execution evidence.

Each cross-target package lock covers its frontend, packing tools,
complete assembly recipe and selected backend files.

The driver detects missing final newlines between files and preserves CRLF source positions. Supply up to 64 regular files in dependency order (the 16-module/64 KiB language limits still apply). The output must be a **new path**; it is published only after a successful compile. Existing outputs, symlinks and source files are never overwritten. Use `--` before filenames that begin with a dash.

A module diagnostic includes its original `file:line:byte-column` for unchanged input. When specialization changes the bundle, it maps to the original line only. Generic diagnostics retain `GEN code offset` and their original source location. On a portable compiler error, the original `Insi E… at byte …` message is retained and an extra `file:line` is added by [the optional InsiLang source-line index](locations.insi). The native compiler byte offset still refers to the lowered program. Mangling changes column widths, so no original column is claimed for these errors. The build driver is shell orchestration; the specializer, resolver, source maps and emitters are InsiLang. Its temporary files are removed on exit and no network, package manager or runtime resolver is used.

## Local package and optional lock

Instead of passing each source on the command line, put a plain-text
`insi.package` next to the source files:

```text
format 1
target linux-x64
source number.insi
entry app.insi
```

```sh
compiler/modules/build --package examples/modules/package/insi.package -o answer
./answer | od -An -tu1  # 42
compiler/modules/build --package examples/modules/package/insi.package --write-lock -o insi.lock
compiler/modules/build --package examples/modules/package/insi.package --locked insi.lock -o locked-answer
cmp answer locked-answer
```

The first two directives are `format 1` and a target directive:
`target linux-x64`, `target linux-arm64`, `target macos-arm64-object`,
`target windows-x64` or `target wasi`. List zero or more `source` files in dependency order, then
exactly one `entry`. Each file supplies one module; only the entry supplies
`module app`. Paths refer to the manifest's directory, not the shell's
working directory. Paths are case-sensitive ASCII relative paths up to
192 bytes ending in `.insi`. A path component starts with a letter, digit,
or underscore and can also contain dots and hyphens after that. Absolute
paths, parent navigation, symlinks, duplicates, shell expressions and globs
are not accepted. Use one ASCII space after a directive; empty lines and
full-line `#` comments are allowed. LF, CRLF, and no final newline all work.
The manifest fits 16 KiB and 64 path rows; the resolver still applies its own
16-module, 256-function, 32-enum, 28-struct and 64 KiB limits.

`--write-lock` emits a lock only after a successful real build. It refuses
to replace an existing lock. `--locked` compares the lock against the exact
manifest bytes, path order, original source snapshots, decoded seed and
selected build/compiler files (including the exact source recipe for the
selected WASI, Linux ARM64, macOS ARM64 object or Windows x64 generator).
The existing lock format and checks for Linux x86-64, Linux ARM64, macOS
ARM64 objects and WASI are unchanged; locks from a previous driver or
parser revision must be regenerated because their exact toolchain bytes have
changed. No stale lock is accepted just to preserve compatibility.
The launcher executes a private, read-only snapshot of the build driver,
so a concurrent checkout replacement cannot assign a new driver digest to
old executing code.
The lock contains no absolute paths and the same tracked inputs produce
identical output after moving the package directory. Edits to content, target,
toolchain inputs, or even manifest formatting require a new lock. Think of
it as a checksum of selected inputs in a trusted checkout, not a signature
or a security sandbox. The host driver refuses line breaks in input,
output, temporary and resolved filesystem paths rather than silently
normalizing them. A failed or malformed digest also refuses publication.
There is no network, installation, registry,
transitive dependency solver, version selection or package publishing.

Test the local ARM64 cross-target package path on x86-64 Linux:

```sh
bash compiler/modules/test-package-arm64
```

The test independently rebuilds the pinned ARM64 compiler bytes from the
verified x86-64 seed, checks the emitted ELF64/AArch64 header, compares
complete direct, positional, dependency-ordered, locked and cached target
artifacts, verifies ordinary generic lowering and original source error
locations, and confirms cross-target lock mismatch refusal. This verifies
cross-compilation and deterministic artifacts, not native ARM64 execution.
Test the macOS object path separately on Linux x86-64:

```sh
bash compiler/modules/test-package-macos-object
```

The test reproduces the pinned macOS compiler object using the verified
x86-64 seed, independently inspects the Mach-O header, macOS platform,
read/execute text section, symbol tables and relocation count (Python 3 is
used only for this structural QA), compares complete direct, positional,
dependency-ordered, locked and cached object bytes, and checks ordinary
generic lowering and source-mapped errors. It does not link or run the
object. Test the Windows x64 cross-output path separately on Linux x86-64:

```sh
bash compiler/modules/test-package-windows-x64
```

The test independently reproduces the pinned Windows compiler using the
verified x86-64 seed, inspects the ordinary PE32+ machine, console
subsystem, deterministic timestamp and section layout (Python 3 is used
only for structural QA), compares complete direct, positional,
dependency-ordered, locked and cached executable bytes, and checks
ordinary generic lowering and source-mapped compiler errors. It never
runs a Windows artifact. Native Windows execution remains a separate
verification step. Existing Linux x86-64 and WASI package tests remain
available via `bash compiler/modules/test-package`.
### Reuse a successful locked build

The optional local cache avoids repeating dependency planning,
specialization, resolution and target emission when all locked inputs
are unchanged. It still verifies the seed and parses the manifest,
snapshots the toolchain and source bytes, and compares the complete lock
before considering a hit:

```sh
mkdir -m 700 .insi-build-cache
compiler/modules/build --package examples/modules/package/insi.package \
    --locked insi.lock --cache .insi-build-cache -o first-answer
compiler/modules/build --package examples/modules/package/insi.package \
    --locked insi.lock --cache .insi-build-cache -o second-answer
cmp first-answer second-answer
```

The second invocation reports a cache hit on standard error. A key is
the SHA-256 of the entire verified lock, including the target, driver,
compiler seed, selected recipes, manifest and exact original source
bytes. Moving the package to another directory preserves the key.
Changing a tracked input requires a new lock; an outdated lock is
rejected even if its old entry exists. Native and WASI keys are distinct.

The cache must be an existing directory owned by the caller with mode
700 and no symlink components. Linux procfs is used to pin that directory
for the invocation. Entries are read-only directories named
`v1-<key>`; each stores a program (at most 1 MiB) and a small record
with its key, byte size and SHA-256. Publication uses a same-directory
no-clobber rename so concurrent builders cannot expose an incomplete
entry. A hit verifies a bounded copy of the stored program and publishes
a separate file, not a link into the cache. Corrupt, writable or linked
entries fail closed without replacing them or silently rebuilding.
Existing output paths remain errors.

Use a dedicated cache populated only by your own trusted builds. Keep the
checkout, output parent, and temporary directory (`TMPDIR`) trusted and
prefer private directories owned by the caller. The driver is not a
sandbox for shared or adversarial filesystem parents. The
digest detects inconsistent or damaged entries; it does not authenticate
a downloaded artifact, defend against an attacker with your own user
permissions, or guarantee power-loss durability. Never use a shared or
untrusted executable cache. No automatic eviction or network is used.
Delete your unused cache explicitly when no builders are active; an
abruptly killed process can leave an unreferenced staging directory that
is never considered a hit. The cache reuses complete successful package
artifacts, not partially compiled modules; an actual changed package
must still compile. The [cache conformance test](test-cache) covers
both targets, changed inputs, corrupt entries, relocation, checkout
replacement, exact path identity, failed digests, and concurrent publication.

A parser error retains `PKG <code> <line>` plus the manifest location:

| Code | Meaning |
| --- | --- |
| 10 | Manifest exceeds 16 KiB |
| 11 | Unrecognized directive or non-ASCII manifest bytes |
| 12 | Duplicate or out-of-order directive, or unsupported format |
| 13 | Invalid local source path |
| 14 | More than 64 source and entry rows |
| 15 | Duplicate path |
| 16 | Unsupported build target |
| 17 | Missing entry or required header |

Module and portable compiler diagnostics are preserved just as in the direct
build. The [package test](test-package) runs both target outputs, tests
changed source and toolchain bytes, and checks that malformed manifests,
symlinks and failed builds do not publish artifacts.

## Manual build on other hosts

Here is the underlying pipeline, shown for a native executable seed and a host that can run its output. Object-based Apple seeds must first be linked as described in [compiler targets](../targets/README.md). Set `$ic` to the absolute path of the verified compiler and run from the repository root:

```sh
set -euo pipefail
work=$(mktemp -d)
cat stdlib/native/io.insi compiler/modules/modules.insi | "$ic" > "$work/resolve"
chmod 700 "$work/resolve"
cat compiler/modules/result.insi examples/modules/grade.insi examples/modules/app.insi |
    "$work/resolve" > "$work/program.insi"
"$ic" < "$work/program.insi" > "$work/grade"
chmod 700 "$work/grade"
printf '\052' | "$work/grade" | od -An -tu1  # 0 45: success
printf '\176' | "$work/grade" | od -An -tu1  # 7 8: error 7, fallback 8
```

Direct resolver pipelines take already-specialized or non-generic source. The module build driver performs generic specialization automatically. Direct pipelines do not insert separators; keep the compiler step because the resolver is not the type checker. A single bundled
stdin stream is required, so insert a line break between files. No network or
filesystem resolution occurs in the program. The unmodified portable compiler checks the lowered source and emits the program. Without the one-command driver you see its original diagnostics only; the build-time source-line index does not map runtime traps. View-returning
functions must still appear before use. Keep the ordinary compiler path for
flat programs and target-specific server intrinsics.

## Integer results

[The optional result module](result.insi) provides `result.ok(value)`,
`result.err(positive_code)`, `result.is_ok(r)`, `result.code(r)`, and
`result.value_or(r, fallback)`. This makes an expected failure a normal value
instead of a process exit. The two-word data layouts are `[0, value]` and
`[positive_code, 0]`; the accessors check their shape and tags. Malformed records
are programmer errors and fail before stdout drains. The values are immutable
integer vectors with two lanes plus a length word in the existing invocation
arena, not a generic sum type or a new allocator. This library does not
implement exceptions, unwinding or catching runtime traps.

## Contract and diagnostics

Input and generated source each fit 65,536 bytes. At most 16 modules, 256
functions, 32 enums and 28 structs total, with 44 bytes per declaration name, leave room
for deterministic compiler identifiers. Module and other identifiers fit the underlying 48-byte
name limit. Module names and function names are case sensitive. The input is
ASCII-syntax source; bytes inside comments/literals remain subject to native
compiler rules. Declarations, `use` and `module` directives start at column
zero; put qualified names together (no spaces around the dot). Directives can
have trailing spaces or a line comment. Place imports before the first function, enum or struct
of each module. Forward imports and cycles are rejected by dependency-first
order. Only `app` may define `main`; it may not export it. No filesystem paths,
re-exports, aliases, or automatic topological sorting. Generic nominal types
use the bounded explicit specialization contract above.

Specialization diagnostics write `GEN <code> <offset>\n` to stderr,
exit 2, and publish no source.

| Code | Meaning |
| --- | --- |
| 10 | Invalid or excessive name/annotation width |
| 11 | Malformed or misplaced specialization, or invalid literal |
| 12 | Unsupported type argument or template declaration |
| 20 | Excessive number of generated nominal types |
| 30 | Reserved generated-name spelling |
| 40 | Expanded source exceeds 65,536 bytes |

Module diagnostics write `MOD <code> <offset>\n` to stderr, exit 2, and
publish no stdout. Both fields are decimal; the offset is a zero-based input
byte (EOF for missing entry or exhausted output budget).

| Code | Meaning |
| --- | --- |
| 10 | Invalid/oversized identifier |
| 11 | Malformed directive, declaration, qualified call, or literal |
| 20 | Duplicate module, too many modules, or module follows app |
| 21 | Unknown, repeated, later, self, or misplaced import |
| 22 | Invalid, reserved, duplicate, or excessive function or type declaration |
| 23 | Missing application module or entry |
| 30 | Qualified target not directly imported |
| 31 | Qualified symbol not exported by that module |
| 32 | Unknown unqualified function |
| 33 | Unknown unqualified type, ambiguous callable or reserved generated-name prefix |
| 34 | Public signature, field or payload exposes a private local type |
| 40 | Lowered source would exceed the portable source limit |

The resolver indexes declarations and direct-import edges before transforming
function signatures and bodies. Function and nominal type symbols lower to `M01_name`, `M02_name`, etc.,
in the declared module order. `main` is retained. No resolver code or namespace
tables are linked into the generated app; the namespace feature is not a runtime
permission/security sandbox. On pinned Linux x64, the resolver is 18,443 bytes; its WASI form is 12,617 bytes. These are file
sizes, not peak RAM or speed claims. Both targets emitted byte-identical
flat source for the enum example in testing.

[CI regression checks](../../.github/workflows/module-resolver.yml) use the native
seed. [Driver checks](test-build) also execute a cross-compiled WASI program. There is no package registry or implicit module discovery. The standalone seed still accepts flat source, not `module` directly; the driver is an integration layer, not a regenerated seed. Other host drivers and an original-column map for type errors are not yet supplied.

### Graph regression cases

The InsiLang graph planner is checked against 128 deterministic dependency graphs
and nine rejected inputs. The [fixture table](graph-cases.tsv) contains four tab-separated
fields: exit status, base64 input, stdout and stderr (a dash means empty bytes).
The expected ordering was independently verified before freezing the fixtures.
The package test checks every byte against the actual compiled InsiLang planner;
it does not require a JavaScript oracle.
