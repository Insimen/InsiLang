# Check self-compilation on a physical iPhone or iPad

[The runner generator](ios-check.insi) is an InsiLang program. It emits
two small ARM64 Mach-O wrappers, one for the exact source and one for the
full reference object. Link them with the compiler itself in a dedicated
iOS development app. The compiler runs on the device and returns a new
Mach-O object in memory. The test compares its length and every byte
with the original, including headers, code, padding and symbols.
The result stays in memory. No new code is loaded or executed.

## Prepare the three objects

Use the [modular compiler build](../targets/README.md#build-all-formats-from-the-earlier-linux-compiler)
from the same terminal on Linux x86-64. It supplies the verified
`$work/insic-linux-x64`, complete `$work/ios.insi` and `$work/insic-ios.o`.
The source and reference must come from the same revision. Alternatively,
a modular InsiLang compiler running on any native host can compile the
generator. Its output format is always iOS ARM64.

```sh
bash compiler/server/build-packagers --device "$work/insic-linux-x64" "$work"
"$work/build-check" < "$work/ios.insi" > "$work/runner.o"
"$work/build-check" < "$work/insic-ios.o" > "$work/reference.o"
```

Only compiler source is bounded to 65,536 bytes. The native host packager
accepts trusted reference objects up to 1 MiB, and the probe accepts the
same object plus bounded fixture overhead (4 KiB). These are host tools;
the device compiler input limit and workspace are unchanged. Run
`compiler/device/test-packagers VERIFIED_HOST_COMPILER` to check
reference payloads, platform tags and oversize rejection.
The runner's source starts at file offset 656. The complete reference
object starts at file offset 408 of `reference.o`. Each payload has a
little-endian 64-bit length immediately before it. Check both inputs
before signing.

```sh
dd if="$work/runner.o" bs=1 skip=656 count="$(wc -c < "$work/ios.insi")" 2>/dev/null | cmp - "$work/ios.insi"
dd if="$work/reference.o" bs=1 skip=408 count="$(wc -c < "$work/insic-ios.o")" 2>/dev/null | cmp - "$work/insic-ios.o"
```

## Build and run with a development signing team

The [InsiCheck Xcode project](ios/InsiCheck.xcodeproj/project.pbxproj)
already includes the three object references and selects
`_insi_selftest` as the entry point. It supports physical ARM64 iPhone
and iPad devices running iOS 15 or later. If using the prepared device
kit, skip the copy step.

```sh
mkdir -p compiler/device/ios/InsiObjects
cp "$work/runner.o" "$work/reference.o" "$work/insic-ios.o" compiler/device/ios/InsiObjects/
```

1. On a Mac, open `compiler/device/ios/InsiCheck.xcodeproj` with Xcode.
   In the InsiCheck target's **Signing & Capabilities**, select an
   authorized development team and a unique bundle identifier. Keep
   signing material on your Mac.
2. Connect and pair a physical device. Enable Developer Mode if required.
   Select the device as the run destination and use **Product → Run**.
3. Watch the Xcode debug console. The app has no interface. It prints
   a single line to standard error and returns immediately.
4. Require both `InsiLang PASS` and exit status 0. Record the model,
   OS version, commit, compiler SHA-256, console verdict and status.
   A successful build or launch alone is inconclusive.

| Status | Meaning |
| ---: | --- |
| 0 | The whole output matches the compiler object. |
| 1 | The compiler returned an error. |
| 2 | The byte counts differ. |
| 3 | The lengths match but the contents differ. |
| 4 | The runner has already been called in this process. |

Run a negative control in a fresh process. Change one diagnostic string
in a copy of `ios.insi`, regenerate only `runner.o`, relink and sign.
The unmodified compiler and reference must now fail the comparison.
Restore the original source before checking for success again.

## Runtime contract and verification limits

The entry uses a single private 2 MiB zero-filled BSS workspace aligned
to 16 bytes. It relies on demand-zero pages and marks one byte in the
reserved gap after the 64 KiB input region to detect reuse. It is a
single-threaded, once-per-process test. Use the main thread for sufficient
stack space. The only external calls are the linked compiler's
[`_insi_run`](../targets/apple.md#calling-a-compiled-program) and the
platform's `_write` for the verdict.

Native CI (historical CI run 52005739983)
linked the three original device objects with the iPhoneOS SDK and
packaged an unsigned app. The matching and mismatched test inputs were
also checked on Apple Silicon under macOS. Signing, installation and
execution on a physical iOS device remain unverified.
