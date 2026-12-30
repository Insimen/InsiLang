# Stream signed integers on Linux x86-64

Follow the [build and digest checks](../README.md) to make a 344-byte Linux x86-64
command from the [encoder](linux.insi) and [instruction records](text.txt). It reads
signed 32-bit little-endian values on standard input and writes signed 64-bit
little-endian results in the same order. It only calls read, write, and exit. There is
no file path, dynamic loader, external library, interpreter, or heap allocator.

The [fixture encoder](inputs.insi) packs the [16 sample inputs](inputs.txt)
in pairs. After the build, inspect the numbers with GNU coreutils.

```sh
od -An -v -td4 -w4 inputs
./piece < inputs | od -An -v -td8 -w8
```

## Memory and stream behavior

A single 4,096-byte stack buffer serves the entire stream. Each block
holds at most 2,048 input bytes or 512 values. Short reads continue
until the block fills or the reader reaches EOF. The last block can be
shorter. A producer sending fewer than 512 values must close the input
to receive the final results.

The loop works backwards. For a zero-based index `i` it first loads
four bytes at `4 × i`, then writes eight bytes at `8 × i`. The write
cannot touch any earlier unread value. Both affine expressions fit
in signed 64 bits. The signed comparison selects the second result for
equality or greater. One write loop drains the expanded block before
the next read. Interrupted reads and writes retry.

Empty input succeeds with empty output. An incomplete final integer,
a failed read or a returned write error exits with status 2. An invalid
block publishes no values from that block. Earlier blocks can already
be visible. A partial OS write can leave a partial result, and a broken
pipe may terminate the process via SIGPIPE. This is a streaming
interface. Use a fresh staging file and publish only after success if
the entire output must be atomic.

## Review the encoding

The [existing ELF header generator](../../bytes/native-affine-header.insi)
describes a 176-byte header, one read-execute segment, and a non-executable
stack. The text is 21 eight-byte words. In a fixed block record, the first
argument is its byte offset. A negative lane names the target text
offset by magnitude. The encoder computes the signed relative byte from
the byte after the displacement and checks its range. The final long
jump has the fixed displacement `8 - 168 = -160`. Positive byte values
are literals. The records are trusted parts of the compiler.

| Text offsets | Action |
| --- | --- |
| 0–15 | Reserve the scratch space and set up a read |
| 16–41 | Read and retry short or interrupted transfers |
| 42–74 | Check EOF, validate the count, handle exits |
| 75–119 | Sign-extend the input and compute both products, biases and comparison |
| 120–133 | Select the result, store and advance backwards |
| 134–167 | Write results and restart |

`affine(model, arm, add)` takes two flags. Arm 0 is the below-threshold
arm, arm 1 the other. Operation 0 multiplies, operation 1 adds. Every
model constant becomes a signed 32-bit immediate. Its value cannot
change a branch destination or an opcode.

```sh
readelf -hW -lW piece
objdump -b binary -m i386:x86-64 -D -Mintel elf.text
```

## Measurements for the original example

On one Linux x86-64 KVM guest reporting an AMD EPYC 9V74, Hyperfine
1.19.0 measured the generated command with 64 MiB of cached file input
(16,777,216 integers), two warmups and ten timed runs. The command
started once per run. Output went to the null device. The measurements
include process creation and system calls, excluding compilation and
file generation.

| Input | Mean wall time ± standard deviation | Observed range |
| --- | ---: | ---: |
| Random bytes | 34.5 ± 4.5 ms | 28.4–41.5 ms |
| Zero bytes | 30.1 ± 2.0 ms | 27.8–34.6 ms |

A separate sample of the blocked process after writing one full
block showed 16 KiB RSS in Linux `smaps_rollup`. This is a snapshot.
Peak RSS, the parent process, OS buffers, the compiler and the rest
of an application have different memory costs. These figures apply
only to this example and host. New random data and other machines
will give different timings.

To repeat the timing in a scratch directory with at least 128 MiB free,
use the already verified executable. Hyperfine discards output by default.

```sh
head -c 64M /dev/urandom > mixed.i32
head -c 64M /dev/zero > zero.i32
hyperfine --shell=none --warmup 2 --runs 10 --input mixed.i32 ./piece
hyperfine --shell=none --warmup 2 --runs 10 --input zero.i32 ./piece
```

Tests on both sources compared all 16 reference results, fragmented
input, 511, 512 and 513 values, empty input, a short final integer
both before and after a full block, a closed input descriptor and
output to `/dev/full`. A separate check compared all 128 MiB of
output from the random sample with an earlier branching implementation
during development.
