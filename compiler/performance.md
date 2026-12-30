# Compiler measurements

These measurements compare two earlier compiler revisions. For the
current build see [decoded sizes](targets/README.md),
[search and HTTP results](benchmarks/bulk/README.md) and the separate
[signed INT8 workload](benchmarks/README.md).

The [modular frontend](core.insi) indexes functions in 256 buckets,
checks the full spelling on collisions and patches calls to known
addresses immediately. An unresolved call takes one 64-bit slot.
A bounded fold processes declarations. The [ARM64 generator](targets/arm64.insi)
uses fewer instructions for small constants and writes short sequences
without allocating an integer vector for each one.

## Same input, same output

Both Linux x86-64 compilers built the same 32,670-byte source from
`dd286d1`. Both produced the original 27,760-byte Linux executable with
SHA-256 `1d1afe70deb324df9daf63f72047cb19a397a9efdade10c91cd21f23474f21dd`.
The input stayed fixed so a change in source size would not affect the
comparison.

The measurements used a Linux x86-64 VM reporting an AMD EPYC 9V74,
Hyperfine 1.19.0, direct process execution, 30 warmups and 300 measured
runs per compiler in each order. The median includes process startup,
reading stdin, compilation and writing the result to a discarded stream.

| Run order | Before (`dd286d1`) | After (`86889d6`) | Median time reduction |
| --- | ---: | ---: | ---: |
| Before, then after | 4.611 ms | 2.802 ms | 39.2% |
| After, then before | 5.224 ms | 2.746 ms | 47.4% |

Timing varied on this shared machine. These figures describe one
compiler workload. They do not predict the speed of compiled programs
or performance on another host.

## Resident memory

Three samples per compiler were taken at the same point after code
generation. A full Linux pipe held the process at its first stdout
write. The wait channel was `anon_pipe_write`. After sampling
`/proc/PID/smaps_rollup`, the pipe was drained and the generated
executable compared to the original.

| Metric | Before | After |
| --- | ---: | ---: |
| Resident set (RSS) | 136–140 KiB | 124 KiB |
| Anonymous proportional set | 108–112 KiB | 96 KiB |
| File-backed proportional set | 28 KiB | 28 KiB |

These **snapshots** cannot establish the peak RSS. The fixed 2 MiB
virtual workspace is unchanged. The OS allocates physical pages on
demand. Input size, recursion, literals and the number of forward
calls affect which pages a compilation touches.

## Decoded compiler sizes

| File | Before (bytes) | After (bytes) | Change |
| --- | ---: | ---: | ---: |
| `insic-linux-x64` | 27,760 | 28,149 | +389 |
| `insic.exe` | 35,840 | 36,352 | +512 |
| `insic-arm64` | 42,084 | 40,400 | −1,684 |
| `libinsi.so` | 42,768 | 41,476 | −1,292 |
| `insic-macos.o` | 44,480 | 42,712 | −1,768 |
| `insic-ios.o` | 41,584 | 40,272 | −1,312 |
| `insic.wasm` | 18,276 | 18,500 | +224 |

The two Apple sizes cover linkable objects. Signing and application
packaging add platform-dependent overhead. For small programs, include
only the [library modules](../stdlib/README.md) that the program calls.

## Repeat the time comparison

Use a trusted checkout with both revisions on Linux x86-64. These
commands use an empty temporary directory. The two revisions contain
the same seed format.

```sh
set -euo pipefail
work=$(mktemp -d)
git show dd286d1:compiler/core.insi > "$work/before.insi"
git show dd286d1:compiler/targets/x64.insi >> "$work/before.insi"
git show dd286d1:compiler/targets/linux-x64.insi >> "$work/before.insi"
git show dd286d1:compiler/seeds/insic-linux-x64.hex | tr a-f A-F | basenc --base16 --decode > "$work/before"
git show 86889d6:compiler/seeds/insic-linux-x64.hex | tr a-f A-F | basenc --base16 --decode > "$work/after"
cd "$work"
printf '%s  %s\n' c4ca6e6dcbb16d558dc65abd70e717b80cf691d9f4c1353e2507f031d45eed46 before.insi \
  1d1afe70deb324df9daf63f72047cb19a397a9efdade10c91cd21f23474f21dd before \
  92ae66e05d2cb2c1db5c02bd36c4cc3374c7437f3f34f0e700271654bbbc0c83 after | sha256sum --check
chmod 700 before after
./before < before.insi > old-output
./after < before.insi > new-output
cmp before old-output
cmp old-output new-output
hyperfine -N --input before.insi --warmup 30 --runs 300 --export-json measured.json ./before ./after
hyperfine -N --input before.insi --warmup 30 --runs 300 --export-json reversed.json ./after ./before
```
