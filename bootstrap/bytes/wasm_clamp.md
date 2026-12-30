# Emit a typed WebAssembly clamp

[Header source](wasm_clamp_header.insi) and [body source](wasm_clamp_body.insi)
generate a **96-byte WebAssembly module** with one export:

```text
clamp32(value: i32, lower: i32, upper: i32) -> i32
```

After converting a sensor reading to an integer, a host can use this
function to clip it to a configured interval. The value and the two
bounds are independent signed 32-bit inputs. The module first checks
that `-limit <= lower <= upper <= limit`, then returns `lower` if the
value is below the interval, `upper` if it is above, or the unchanged
value otherwise. Invalid bounds trap; they are not swapped or clipped.
For valid bounds the result is always inside the supplied interval,
even at either end of the `i32` input range.

The **generation input** `limit` sets the outer range and must be an
integer from 1 through 4,096. In the InsiLang body source, change
`allow_zero_span` from `1` to `0` to reject `lower == upper` as well.
The constants and three conditional blocks are instructions in the
emitted WASM. Neither the file assembly nor the caller implements the
clamp. No imports, linear memory, table, global, or start function are
declared. Calls do not access files, networking, storage, or a clock.

## Reproduce and run locally

From the repository root on Linux x86-64 with GNU coreutils and an
existing Node runtime, use the digest-pinned
[experimental byte emitter](README.md). This test only writes in its
own temporary directory. It does not install a runtime or use a server.

```sh
(
    set -eu
    export LC_ALL=C
    umask 077
    test "$(uname -s)" = Linux
    test "$(uname -m)" = x86_64
    pkg=bootstrap/bytes
    qa=$(mktemp -d ./.insi-wasm-clamp.XXXXXXXX)
    trap 'rm -rf -- "$qa"' 0
    mkdir -- "$qa/a" "$qa/b" "$qa/c" "$qa/d" "$qa/bad"
    sed 's/let allow_zero_span = 1/let allow_zero_span = 0/' \
        "$pkg/wasm_clamp_body.insi" > "$qa/strict.insi"

    build() {
        stage=$1
        body=$2
        limit=$3
        tr 'a-f' 'A-F' < "$pkg/linux-x86_64.hex" |
            basenc --base16 --decode > "$stage/seed" || return 2
        if ! printf '%s  %s\n' 'd2716b2e8394d7857a763152f4f8bf71a25f92595384bc5de8039f6291bcff8a' \
            "$stage/seed" | sha256sum --check --status; then
            printf '%s\n' 'InsiLang byte emitter checksum failed.' >&2
            return 2
        fi
        chmod 700 "$stage/seed" || return 2

        { cat -- "$body" &&
            printf '%s\n' '%%' "range_policy($limit)" 'range_guard(0)' 'range_guard(1)' \
                'order_guard(0)' 'clamp_branches(0)' 'clamp_branches(1)' 'clamp_result(0)'; } |
            "$stage/seed" > "$stage/body" || return 2
        { cat -- "$pkg/wasm_clamp_header.insi" &&
            printf '%s\n' '%%' 'type_section(0)' 'type_section(1)' 'export_section(0)' \
                'export_section(1)' 'start_code(0)'; } |
            "$stage/seed" > "$stage/header" || return 2

        test "$(wc -c < "$stage/header")" -eq 40 || return 2
        test "$(wc -c < "$stage/body")" -eq 56 || return 2
        cat -- "$stage/header" "$stage/body" > "$stage/assembled" || return 2
        ln -T -- "$stage/assembled" "$stage/clamp32.wasm"
    }

    build "$qa/a" "$pkg/wasm_clamp_body.insi" 1000
    build "$qa/b" "$pkg/wasm_clamp_body.insi" 1000
    cmp -- "$qa/a/clamp32.wasm" "$qa/b/clamp32.wasm"
    build "$qa/c" "$pkg/wasm_clamp_body.insi" 8
    build "$qa/d" "$qa/strict.insi" 1000

    printf '%s  %s\n' \
        '44252126639d82c92aa252d98ca9b3ff1c24c6e66df27b84c57aeef3ea13b8ab' "$qa/a/clamp32.wasm" \
        'b79bdec88394186644673f7c183b48311fe520df5f1cde2ecae949073da6a102' "$qa/c/clamp32.wasm" \
        'c105ff6420fa1a939aeccfa9a80eb04edb251f9b0c53267f4b4b70be86d7364b' "$qa/d/clamp32.wasm" |
        sha256sum --check --status

    if build "$qa/bad" "$pkg/wasm_clamp_body.insi" 4097 2> "$qa/stderr"; then
        exit 2
    fi
    test ! -e "$qa/bad/clamp32.wasm"
    test ! -s "$qa/bad/body"
    printf '%s\n' 'Invocation record 1: Module range must be between 1 and 4096.' |
        diff -u - "$qa/stderr"

    node - "$qa/a/clamp32.wasm" "$qa/c/clamp32.wasm" "$qa/d/clamp32.wasm" <<'NODE'
const assert = require('node:assert/strict');
const fs = require('node:fs');
function load(path) {
  const bytes = fs.readFileSync(path);
  assert.equal(bytes.length, 96);
  assert.equal(WebAssembly.validate(bytes), true);
  assert.equal(WebAssembly.validate(bytes.subarray(0, 95)), false);
  const module = new WebAssembly.Module(bytes);
  assert.deepEqual(WebAssembly.Module.imports(module), []);
  assert.deepEqual(WebAssembly.Module.exports(module), [{name:'clamp32',kind:'function'}]);
  const clamp = new WebAssembly.Instance(module).exports.clamp32;
  assert.equal(clamp.length, 3);
  return clamp;
}
const [normal, smaller, strict] = process.argv.slice(2).map(load);
const examples = [-2147483648, 17, 2147483647].map(x => normal(x, -500, 500));
assert.deepEqual(examples, [-500, 17, 500]);
assert.equal(normal(-40, 7, 7), 7);
assert.equal(smaller(42, -8, 8), 8);
assert.throws(() => normal(0, 10, -10), WebAssembly.RuntimeError);
assert.throws(() => normal(0, -1001, 500), WebAssembly.RuntimeError);
assert.throws(() => smaller(42, -10, 10), WebAssembly.RuntimeError);
assert.throws(() => strict(-40, 7, 7), WebAssembly.RuntimeError);
console.log(examples.join('\n'));
NODE
)
```

Expected standard output:

```text
-500
17
500
```

## Review the module and the host boundary

| Byte offsets | Emitted content |
| --- | --- |
| 0–38 | WASM preamble and sections for the type, function, export and code sizes. |
| 39–41 | One signed 32-bit local declaration. |
| 42–46 | Load the encoded limit into the local. Bytes 43–44 are its two-byte signed LEB128 encoding. |
| 47–70 | Check the three bound predicates with signed comparisons; `if` at byte 67 traps on failure. The order comparison at byte 65 is `i32.gt_s` or `i32.ge_s`. |
| 71–92 | Take the lower or upper return branch when needed. |
| 93–95 | Otherwise return the unchanged input. |

The byte emitter writes one little-endian word per invocation and
does not combine files on its own. The header stage has five words;
the body has seven. The staging recipe only publishes the assembled
temporary module after both succeed and match expected lengths.
A failed body record leaves no partial body on standard output.

A host must validate **three exact signed 32-bit integers** before
crossing its FFI boundary. For example, JavaScript number conversion
can truncate or wrap values, so do not pass unchecked form fields
directly to the export. Handle a WASM trap as an invalid request.
The small Node block above is only an offline verification fixture;
no host integration ships with the module.

Local verification generated and loaded a module for **every allowed limit**
(1–4,096). It exercised signed endpoint values, all three result branches,
inverted and out-of-range bounds, malformed artifacts and generation input,
and compared 175 result cases against the ordinary Insi `clamp_int`.
The two rebuilds were byte-identical for the same input. Changing the
limit altered only its encoded constant; editing zero-width policy changed
one opcode and the corresponding trap behavior.

This builds one small WASM function, not arbitrary Insi code or a
runtime for apps. Node 24.24.0 on Linux x86-64 was tested. Browser,
desktop host integration, Android, and iOS are not verified. There
is no generated `.wasm` checked in and no full bootstrap rebuild.
