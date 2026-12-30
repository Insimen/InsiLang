# Apple Silicon objects

The [macOS](macos.insi) and [iOS device](ios.insi) targets combine the
[same ARM64 code generator](arm64.insi) and [Mach-O writer](apple.insi).
Each invocation produces one linkable object. The macOS object offers
both a terminal entry and a callable function. The iOS device object
offers only the function. Its platform tag targets physical devices.
An ARM64 simulator requires a different platform tag.

## Cross-compile an example

From the repository root, continue in the [modular Linux build](README.md#build-all-formats-from-the-earlier-linux-compiler)
session with `$work/insic-linux-x64` available on Linux x86-64.

```sh
set -euo pipefail
cat compiler/core.insi compiler/targets/arm64.insi compiler/targets/apple.insi \
    compiler/targets/macos.insi > "$work/macos.insi"
cat compiler/core.insi compiler/targets/arm64.insi compiler/targets/apple.insi \
    compiler/targets/ios.insi > "$work/ios.insi"
"$work/insic-linux-x64" < "$work/macos.insi" > "$work/insic-macos"
"$work/insic-linux-x64" < "$work/ios.insi" > "$work/insic-ios"
chmod 700 "$work/insic-macos" "$work/insic-ios"
cat stdlib/native/io.insi examples/selfhost/sum.insi > "$work/sum.insi"
"$work/insic-macos" < "$work/sum.insi" > "$work/sum-mac.o"
"$work/insic-ios" < "$work/sum.insi" > "$work/sum-ios.o"
```

Each compiler runs on Linux and emits ARM64 instructions. InsiLang writes
the objects directly. For an optional structural check, LLVM 19 can
inspect and link both files without an Apple SDK.

```sh
llvm-objdump-19 --macho --private-headers --syms "$work/sum-mac.o"
llvm-objdump-19 --macho --private-headers --syms "$work/sum-ios.o"
ld64.lld-19 -arch arm64 -platform_version macos 13.0 13.0 -e _start \
    -o "$work/mac-link-check" "$work/sum-mac.o"
ld64.lld-19 -arch arm64 -platform_version ios 15.0 15.0 -dylib \
    -o "$work/ios-link-check.dylib" "$work/sum-ios.o"
```

These checks cover object layout, symbol resolution and linkability.
See [native verification](#native-verification) for the Apple Silicon
and SDK tests. The Linux link check creates no app bundle or provisioning
profile. Link the device object into a signed host app with its own
entry point and signing configuration.

## Terminal entry on macOS

On an Apple Silicon Mac with Xcode command-line tools, copy `sum-mac.o`
to a fresh directory and link against the installed system SDK. The
following device check should print `42` followed by a newline.

```sh
set -eu
sdk=$(xcrun --sdk macosx --show-sdk-path)
version=$(xcrun --sdk macosx --show-sdk-version)
xcrun ld -arch arm64 -platform_version macos 13.0 "$version" \
    -syslibroot "$sdk" -e _start sum-mac.o -lSystem -o sum-mac
printf '17\n25\n' | ./sum-mac
```

The experimental `_start` entry asks the Darwin kernel for a zero-filled
2 MiB private mapping, reads stdin to EOF and calls `_insi_run`. It drains
stdout on success or stderr on failure, then exits with status 0 or 2.
It retries interrupted reads and writes and checks for a 65,537th input
byte. Direct Darwin system calls are a private OS interface and can
change between releases. The callable entry needs no Darwin system calls.

## Calling a compiled program

Use the ARM64 calling convention for the Mach-O symbol `_insi_run`.
Link one generated program per symbol name.

1. Supply a private, zero-initialized, writable 2 MiB workspace aligned
   to at least 16 bytes. Copy the input to its first bytes. Pass the base
   address in X0 and the byte count from 0 through 65,536 in X1.
2. Interpret the return value in X0 as a signed 64-bit integer. A
   nonnegative result is the output length. A negative result signals
   an error with `-(result + 1)` diagnostic bytes, possibly zero.
3. Read the corresponding bytes at workspace offset 1,048,576. The
   output area can hold up to 1 MiB. For the sum example, the six
   bytes `17`, LF, `25`, LF produce length 3 and the bytes `42`, LF.
4. Consume the result before clearing or releasing the workspace.
   Clear the whole workspace before reuse. Concurrent calls require
   separate workspaces.

The caller supplies the native stack as well as the workspace. Strings
and binary output use explicit lengths. No trailing NUL is guaranteed.

## Format

| File region | Contents |
| --- | --- |
| 0–311 | ARM64 Mach-O object header, one segment with a read/execute section, build version, symbol and dynamic symbol table commands |
| 312–319 | Alignment padding |
| 320–1,087 | Shared ARM64 runtime with `_insi_run` at section offset 0 |
| 1,088–1,343 on macOS | Terminal entry `_start` at section offset 768 and padding |
| From 1,344 on macOS or 1,088 on iOS | Program functions and inline literals |
| At the next eight-byte boundary | External symbol records and NUL-terminated names |

The writer marks the minimum OS as macOS 13.0 or iOS 15.0 and records
no SDK version. It keeps `__TEXT,__text` together so relative branches
and literal references remain valid. There are no undefined symbols or
relocation records in the object.

## Reproduce the compiler objects

The [full build](README.md#build-all-formats-from-the-earlier-linux-compiler)
produces `insic-macos.o`, `insic-ios.o` and their corresponding complete
`.insi` sources. The [hex seeds](../seeds/) are another starting point.
On a Mac, decode a seed with `xxd -r -p` and check `shasum -a 256`
against the [manifest](../seeds/SHA256SUMS). The macOS compiler emits
Mach-O **objects**. Link each stage to run it. Compare the objects because
the platform linker may add signatures or other metadata.

```sh
set -eu
xxd -r -p compiler/seeds/insic-macos.o.hex > insic-macos.o
grep '  insic-macos.o$' compiler/seeds/SHA256SUMS | shasum -a 256 -c -
cat compiler/core.insi compiler/targets/arm64.insi compiler/targets/apple.insi compiler/targets/macos.insi > macos.insi
sdk=$(xcrun --sdk macosx --show-sdk-path)
version=$(xcrun --sdk macosx --show-sdk-version)
xcrun ld -arch arm64 -platform_version macos 13.0 "$version" -syslibroot "$sdk" -e _start insic-macos.o -lSystem -o insic-mac
./insic-mac < macos.insi > mac-stage1.o
cmp insic-macos.o mac-stage1.o
xcrun ld -arch arm64 -platform_version macos 13.0 "$version" -syslibroot "$sdk" -e _start mac-stage1.o -lSystem -o mac-stage1
./mac-stage1 < macos.insi > mac-stage2.o
cmp mac-stage1.o mac-stage2.o
```

For iOS link the verified `insic-ios.o` into a host app signed for the
device. Bundle `ios.insi` as data, pass its bytes through the callable
entry described above and compare the result with the original object.
To run a new build, link that output on the development host and sign
and install the new app. The compiler never executes a downloaded object.
Allow more than 1 MiB of available stack for the guard and temporary
values. The compiler has no entitlement, provisioning profile or app UI.

## Native verification

The Apple Silicon job (historical CI run 52005739983)
ran the two macOS rebuilds and the language, library and binary I/O tests.
It linked the device test with the iPhoneOS SDK and built an unsigned
app. The [test adapter](../device/apple-probe.insi) places the unchanged
ARM64 instructions of the iOS buffer function in a macOS object. It
adjusts the platform tags of the two test fixtures for this Mac run.
The function generated the original iOS object byte for byte. A second
run with an altered diagnostic string failed the comparison as expected.

See the [device project and signing instructions](../device/ios-check.md)
for the remaining physical iPhone or iPad test. macOS execution checks
the code generator and its calling convention. Only a signed app on
the device can confirm the iOS runtime behavior.
