# Apple monotonic host adapter

This optional Swift adapter reads `DispatchTime.now().uptimeNanoseconds`, rounds down
to milliseconds, and writes the [Linux-compatible v0 wire
format](../README.md#monotonic-milliseconds-v0). The values share one monotonic
origin, not wall time. Compare them only within the same backend, device, and clock
scope.

The standalone executable accepts no arguments. It matches exactly
eight ASCII bytes `mono-ms\n`, then checks for EOF with a ninth bounded
read. A malformed or incomplete request never reaches the clock. The
library sampler itself returns `nil` unless explicitly passed `optedIn: true`.
Only a complete valid request can generate one nonnegative signed
64-bit decimal result and LF. Failures return nonzero; a host must
also discard any output if the final write fails or is incomplete.
There is no internal I/O timeout. A caller that needs a deadline must
enforce it, especially if a sender might withhold EOF.

This is Apple host glue, not a Swift compiler, evaluator or port of
InsiLang. The stock CLI is unchanged. There is no guest import, native
selector bridge, dynamic function call, or implicit device access.

## Build and check on an authorized Mac

From this directory with Xcode and the macOS SDK already available:

```sh
(
    set -eu
    test "$(uname -s)" = Darwin
    test "$(uname -m)" = arm64
    printf '%s  %s\n' \
        'ec8c9f9f6fc9e4ee62aa787403dce47ff3646694b1a0a6658419e65a76f5a125' InsiMonotonicV0.swift \
        'd15254f68f531c1473b2cdc023bfcfa729fb54e4f9a34eb43f86e1de7f41b01c' main.swift |
        shasum -a 256 -c
    work=$(mktemp -d ./insi-apple-clock.XXXXXXXX)
    trap 'rm -rf -- "$work"' 0
    xcrun --sdk macosx swiftc -target arm64-apple-macos13.0 \
        -O -whole-module-optimization InsiMonotonicV0.swift main.swift \
        -o "$work/insi-mono-apple"
    printf 'mono-ms\n' | "$work/insi-mono-apple" > "$work/sample"
    test "$(wc -l < "$work/sample" | tr -d ' ')" -eq 1
    grep -Eq '^(0|[1-9][0-9]{0,18})$' "$work/sample"
    if printf 'mono-ms\n\n' | "$work/insi-mono-apple" > "$work/rejected"; then
        exit 2
    fi
    test ! -s "$work/rejected"
    cat "$work/sample"
)
```

The build is temporary and does not install or sign a release. The
sample is a native clock reading with an unspecified origin.

## Verified scope

The exact two Swift files above were built and exercised on one
Apple Silicon Mac with **Xcode 27.3, Swift 6.4.4 and the macOS 27.3 SDK**,
using the `arm64-apple-macos13.0` deployment target. That is a target
setting, not a runtime test on macOS 13. A temporary harness verified
32 nondecreasing valid results and rejected nine malformed or
extra-argument requests without stdout. The tested temporary Mach-O
had SHA-256 `dd736a034c8f76d97908b7c03033930ce4273a3594f884f3866cf11d42827bd3`;
this is identification of what was tested, not a compiler-independent
rebuild checksum. No binary or Python harness is committed.

Only the typed sampler is relevant to a future iOS app: iOS cannot
use the standalone executable as a packaged command. No iOS app/device
runtime, Intel Mac, SwiftUI panel, app packaging, privacy-manifest
declaration, signing or release is verified here. Review Apple’s
required-reason API rules for the actual app before distribution.

Apple references: [DispatchTime uptime](https://developer.apple.com/documentation/dispatch/dispatchtime/uptimenanoseconds),
[bounded FileHandle reads](https://developer.apple.com/documentation/foundation/filehandle/read%28uptocount%3A%29),
[required-reason APIs](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitype).

## InsiLang-native replacement candidate

The standalone wire adapter has a pure InsiLang
[object generator](monotonic.insi). It emits ARM64 machine instructions,
a Mach-O header and the eleven relocations needed to link the public
macOS `read`, `clock_gettime` and `write` functions. No Swift or C
source is involved in this candidate. The system SDK/linker is still
required. The adapter uses Darwin's `CLOCK_UPTIME_RAW` (8), a
monotonic uptime clock that excludes suspended time. It validates
the timespec and signed millisecond range before emitting a decimal
result, rejects incomplete reads, and treats a short/error write as
failure. It does not add a clock import to guest InsiLang programs.

Build the generator with the verified Linux x86-64 seed and produce an
object. The generator takes no input.

```sh
set -eu
work=$(mktemp -d)
xxd -r -p compiler/seeds/insic-linux-x64.hex > "$work/insic-linux-x64"
(cd "$work" && grep '  insic-linux-x64$' "$OLDPWD/compiler/seeds/SHA256SUMS" | sha256sum -c -)
chmod 700 "$work/insic-linux-x64"
cat stdlib/native/io.insi stdlib/native/binary.insi compiler/targets/apple.insi \
    bootstrap/host/apple/monotonic.insi > "$work/clock-generator.insi"
"$work/insic-linux-x64" < "$work/clock-generator.insi" > "$work/clock-generator"
chmod 700 "$work/clock-generator"
"$work/clock-generator" </dev/null > "$work/clock.o"
```

Transfer only the generated object to a temporary directory on an
authorized Apple Silicon Mac. With the installed macOS SDK, link and
run the executable using the normal C-runtime startup entry (the linker
driver receives only an object file, not a C source file):

```sh
xcrun --sdk macosx clang -arch arm64 -mmacosx-version-min=13.0 clock.o -o clock
printf 'mono-ms\n' | ./clock
```

The candidate has been verified on Linux by inspecting its Mach-O
structure, disassembling the emitted ARM64 instructions and executing
an independent instruction model with mocked host operations. It has
not yet been validated on actual Apple hardware. Required native
checks include successful linking, 32 valid nondecreasing readings,
the original nine malformed/extra-argument cases, no stdout on
rejection, and withholding EOF until the caller's deadline. The Swift
adapter remains the verified implementation until those checks pass.
The candidate replaces the standalone executable contract; it does not
provide a Swift-callable typed library or a signed iOS application.
