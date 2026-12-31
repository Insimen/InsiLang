# Bounded form field validation

`form.insi` validates caller-provided `[byte]` views. It is an ordinary
application helper for already decoded form fields; it does not parse HTTP
requests, URL encoding or JSON, choose a character normalization, check
identity or permissions, open files, or render any output. Use it after
transport and field lookup, and before application-specific decisions.
The caller must provide valid views and truthful presence flags. It does
not make arbitrary text safe for HTML, commands or other contexts.

Include `stdlib/native/utf8.insi`, `stdlib/web/views.insi`, then
`stdlib/web/form.insi` in a source unit. All functions are written in
InsiLang and make no external calls. The text and identifier functions
use no scratch slots. The integer function writes only the caller-selected
slot on success. The existing UTF-8 scanner and bounded decimal helper
are reused; there is no extra allocator or parser state.

## Status contract

All three functions return a numeric status:

| Status | Meaning |
| --- | --- |
| 0 | Present value accepted |
| 1 | Missing optional field (accepted absence, no integer result) |
| 2 | Missing required field |
| 3 | Invalid rule, flags, absent-but-nonempty view or result slot |
| 4 | Too short |
| 5 | Too long |
| 6 | Malformed identifier, text, or integer |
| 7 | Integer not representable or outside inclusive interval |

`present` and `required` must each be exactly `0` or `1`. A missing
field (`present=0`) must be represented by an empty view. A supplied
empty field (`present=1`) is distinct; the length or syntax policy
controls whether it is accepted. Required means presence, not
necessarily nonempty content. For nonempty text set `minimum=1`.

Invalid rule configuration takes precedence over presence, and presence
precedes content validation. For identifiers, byte lengths are checked
before spelling. For text, the absolute byte cap is checked before
UTF-8 validity, ASCII control rejection and scalar length. For integers,
byte length precedes decimal syntax, representability and interval.
Error statuses are deterministic even when several conditions fail.

## Calls

`form_identifier(value, present, required, minimum, maximum)` accepts
exactly the ASCII identifier grammar `[A-Za-z_][A-Za-z0-9_]*` with byte
length `minimum..maximum`, where `1 <= minimum <= maximum <= 128`.

`form_text(value, present, required, minimum, maximum)` accepts validated
UTF-8, with no ASCII C0 control bytes (`0..31`) or DEL (`127`). It is
intended for ordinary single-line form text. The rule limits Unicode
scalar count (not bytes, grapheme clusters or rendered glyphs), where
`0 <= minimum <= maximum <= 4096`. The absolute byte limit is 16,384.
The function neither strips whitespace nor rejects all non-ASCII control
or formatting characters. Add domain-specific policies separately.

`form_integer(value, present, required, minimum, maximum, result_slot)`
accepts an optional minus followed by one or more ASCII decimal digits,
without spaces, plus, fraction or exponent. The input is at most 20 bytes,
including the optional minus, with at most 19 digits. Within that limit
leading zeros and `-0` are allowed. The inclusive bounds may be any
signed 64-bit integers with `minimum <= maximum`; accepted results are
exact (`-9223372036854775808` through `9223372036854775807`). The bounded
prefix parser validates the magnitude before combining its final digit,
including signed MIN without first constructing an unrepresentable
positive value. `result_slot` must be `0..65535`. Only status `0` writes
that slot; every other status leaves it unchanged. The caller owns this
slot and must not overlap live library state.

Example, accepting between one and 100 units in a supplied field:

```insi
fn main(n)
    let status = form_integer(bytes(0,n),1,1,1,100,2000)
    if status == 0
        write_int(0,get(2000))
    else
        write_int(0,status)
```

The example additionally needs `stdlib/native/io.insi` for output.

## Verify

```sh
bash compiler/tests/test-form.sh "$INSIC"
bash compiler/tests/test-form.sh "$WASI_RUNNER" "$INSIC_WASM"
```

The independent Python QA oracle exercises the identical InsiLang module
on native and WASI targets, including presence and rule precedence, exact
ASCII identifier bounds, combining marks and astral Unicode, malformed
UTF-8, 4,096 scalar/16,384 byte boundaries, signed extrema, overflow,
inclusive intervals and unchanged scratch on failure. It uses synthetic
byte views only and is not an application dependency.
