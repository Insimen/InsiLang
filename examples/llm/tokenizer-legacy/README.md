# Tokenizer to legacy inference, fixture only

On Linux x86-64, connect the [InsiLang tokenizer](../tokenizer/README.md) to the
unmodified [legacy Llama decoder](../llama.insi) for **one deterministic synthetic
checkpoint**. This test does not provide a general tokenizer adapter or prove
compatibility with text models.

The original untied test fixture has only four token IDs and carries no
tokenizer metadata. This example explicitly assigns its IDs 0–3 to the
same numbered **literal byte tokens** from our byte-level tokenizer. The
proof prompt is the two valid UTF-8 control bytes `00 01`. It is a test
sequence, not a natural-language prompt. Ordinary text, all merged token
IDs and other checkpoints are rejected; inference returns decimal token
IDs, not generated text.

## Safety and wire format

The bridge consumes `LBP1`, one worker byte, three reserved zero bytes
and a u32 little-endian prediction count. The remainder is a complete
`IBT1` tokenizer result: magic, u16 count, two reserved zero bytes, then
exactly that many u32 little-endian IDs. Counts must be nonzero, workers
must be 1–16, and prompt count + prediction count − 1 must fit the fixture's
eight-position context. Only IDs 0–3 are accepted. IDs are copied
byte-for-byte to the legacy request after its five-byte worker/prediction
header. No remapping, default beginning-of-sequence token or endian
conversion is applied to IDs.

FD 3 must reference the same stable regular-file snapshot for both
the bridge and the decoder. Before emitting any request, the bridge
requires the checkpoint to have the precise fixture length and compares
**all bytes**, including the weights and final partial word, to a compact,
reproducible certificate. The built-in certificate records the 74
nonzero eight-byte word positions; every unlisted byte must be zero.
A checkpoint with the same vocabulary size and header but different
weights still fails. The checker opens no descriptor itself. It does not
lock a file or defend against concurrent replacement: use an immutable
private snapshot from the fixture generator, as below. The certificate
matches a known fixture, not a trust mechanism for third-party models.

## Reproduce

At the repository root on Linux x86-64, build the
[server compiler](../../../compiler/server/README.md#build-from-the-linux-seed)
so `$server` points to the executable and `$ic` points to the portable
compiler. Keep the scratch directory from that setup in `$work`.

```sh
set -euo pipefail
umask 077
src=examples/llm/tokenizer-legacy
cat stdlib/native/{io,binary}.insi stdlib/math/{decay,scientific}.insi \
    stdlib/llm/{parallel,llama}.insi examples/llm/llama.insi |
    "$server" > "$work/llama"
cat stdlib/native/binary.insi compiler/server/tests/llama-fixture.insi |
    "$server" > "$work/fixture"
cat stdlib/native/{io,binary}.insi "$src/make-certificate.insi" |
    "$server" > "$work/make-certificate"
cat stdlib/native/{io,binary}.insi "$src"/{fixture-certificate,bridge}.insi |
    "$server" > "$work/bridge"
cat stdlib/native/{io,binary,utf8}.insi stdlib/llm/bpe.insi \
    examples/llm/tokenizer/main.insi | "$ic" > "$work/tokenizer"
chmod 700 "$work"/{llama,fixture,make-certificate,bridge,tokenizer}

"$work/fixture" < /dev/null > "$work/untied.bin"
printf '%s  %s\n' \
    3b61c03a34dfcc97167f19ee7023adcce6a7438658bde93e790acee9d04da193 \
    "$work/untied.bin" | sha256sum --check
"$work/make-certificate" < "$work/untied.bin" | cmp - "$src/fixture-certificate.insi"
chmod 400 "$work/untied.bin"

# Zero BPE merges, two exact literal bytes, no trailing newline.
printf 'IBE1\000\000\002\000\000\001' | "$work/tokenizer" > "$work/ids"
{ printf 'LBP1\001\000\000\000\003\000\000\000'; cat "$work/ids"; } |
    "$work/bridge" 3< "$work/untied.bin" > "$work/bridged"
printf '\001\003\000\000\000\000\000\000\000\001\000\000\000' > "$work/direct"
cmp "$work/direct" "$work/bridged"
"$work/llama" 3< "$work/untied.bin" < "$work/bridged" > "$work/bridged.out"
"$work/llama" 3< "$work/untied.bin" < "$work/direct" > "$work/direct.out"
cmp "$work/bridged.out" "$work/direct.out"
printf '2\n3\n0\n' | cmp - "$work/bridged.out"
```

The bridge and its trimmed build each passed 132 exact byte/request/native
inference comparisons. Both withheld stdout on 25 malformed or incompatible
token frames, 12 wrong checkpoint snapshots and a missing FD 3. The negative
set includes ordinary text tokenized by the same tokenizer, a merged token,
and changed weights in a checkpoint with the same size and header. The
full Linux ELF is 11,011 bytes, or 9,762 bytes after the existing source
trimming pass. No latency, process peak RAM, text quality, or production
inference claim is made.
