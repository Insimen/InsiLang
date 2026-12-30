# WebAssembly target

[web.insi](web.insi) writes one **72-byte** module. Fill each `MODEL` in
[web.txt](web.txt) from the same snapshot, then feed all nine records to the [binary
emitter](../../bytes/README.md) in order. The header checks for five fields and
squares each field in the bounded integer lane range to enforce magnitude 999 or less.
A failed check withholds the whole batch.

The sole export `piece` accepts a signed i32 and returns a signed i64.
The host must range-check the argument before conversion. The module
sign-extends the input once, saves it in a local, and uses a signed
comparison. The largest possible result magnitude is
`2,147,483,648 × 999 + 999`, safely inside i64. There are no imports,
linear memory, globals, tables or start function.

| Bytes | Contents |
| --- | --- |
| 0–15 | Preamble and function type |
| 16–31 | Function and export sections, then code section identifier |
| 32–39 | Sizes, one local and input load |
| 40–48 | Sign extension, local save, threshold, signed less-than and typed conditional |
| 49–59 | Below threshold, multiply the input by the first factor and add the first bias |
| 60–69 | Otherwise, load the other bias first, then add the product |
| 70–71 | End conditional and function |

Each constant occupies two signed LEB128 bytes. The encoder keeps the
low 14 bits, setting the continuation bit only on the first byte.
The threshold starts at offset 44. The first factor and bias start at
52 and 56. The other factor and bias start at 66 and 61. Loading the
second bias first keeps each constant inside one eight-byte output word.

With `[-10,-3,7,125,-50]`, inputs `-11`, `-10`, and `-9` yield `40`,
`-1300`, and `-1175`. WABT 1.0.36 accepts and prints unsigned decimal
bit patterns, so `-10` is passed as `i32:4294967286` and `-1300`
appears as `i64:18446744073709550316`.
