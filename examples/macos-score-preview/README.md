# Optional macOS score preview

Build this Apple Silicon preview from source. It is not an installer or a release.
Enter one signed integer and select **Calculate**. Swift presents the panel and
validates the `Int32`; the statically linked [InsiLang score
function](../../bootstrap/apple-score/README.md) computes the `Int64` result. There is
no alternate Swift scorer, dynamic loader, guest capability, file access, networking,
persistence, analytics, or third-party dependency.

The app does not calculate on launch or while editing. Editing clears
the old result, and invalid input disables **Calculate**. Return submits the
same action. The primary control uses native SwiftUI Liquid Glass on
macOS 26 or later, unless Reduce Transparency or Increase Contrast is
enabled. Those settings and older OS versions select a standard
bordered prominent control. There is no custom blur or animation.

The field uses an explicit accessible name, **Integer**, in addition to
its visible label and example placeholder. This label does not change
how input is validated or how the native score is computed.

## Reproduce a headless build

Use an authorized Apple Silicon Mac with Xcode already installed.
Generate and verify the baseline object using the
[linked-object recipe](../../bootstrap/apple-score/README.md#generate-from-source-on-linux-x86-64).
After transferring it to the authorized development computer, set
`INSI_APPLE_SCORE_OBJECT` to its local path. Run this block from the
InsiLang repository root. It checks source and object digests before
linking. The C declaration and module map are emitted only into this
private build directory. They define an ABI, not a scoring implementation.

```sh
(
    set -eu
    umask 077
    export LC_ALL=C
    test "$(uname -s)" = Darwin
    test "$(uname -m)" = arm64
    pkg="$PWD/examples/macos-score-preview"
    object=$INSI_APPLE_SCORE_OBJECT
    test -f "$object" && test ! -L "$object"
    (cd "$pkg"; shasum -a 256 -c source-sha256.txt)
    work=$(mktemp -d "$PWD/.insi-score-preview.XXXXXXXX")
    complete=0
    trap 'if test "$complete" -eq 0; then rm -rf -- "$work"; fi' 0
    app="$work/InsiLangScore.app"
    exe="$app/Contents/MacOS/InsiLangScore"
    mkdir -p "$app/Contents/MacOS" "$work/interop" "$work/home" "$work/tmp" "$work/cache"
    cp -- "$object" "$work/interop/score.o"
    printf '%s  %s\n' \
        c48d444976ead3b075165a039b2b0d277a83e55538fdea72fcbea299c34f2404 "$work/interop/score.o" |
        shasum -a 256 -c
    cat > "$work/interop/InsiNativeScore.h" <<'HEADER'
#ifndef INSI_NATIVE_SCORE_H
#define INSI_NATIVE_SCORE_H
#include <stdint.h>
int64_t insi_score_v0(int32_t input);
#endif
HEADER
    cat > "$work/interop/module.modulemap" <<'MODULE'
module InsiNativeScore {
  header "InsiNativeScore.h"
  export *
}
MODULE
    printf '%s  %s\n' \
        2592da5eb2a83d82c891cdcb3be786da43753f469443af1911887fa0ba7428af "$work/interop/InsiNativeScore.h" \
        b774a165e4aff97b99eca0e0f40a723fe8ad3f2a41276846e19c9bcad9970b49 "$work/interop/module.modulemap" |
        shasum -a 256 -c
    cp -- "$pkg/Info.plist" "$app/Contents/Info.plist"
    HOME="$work/home"
    TMPDIR="$work/tmp/"
    CLANG_MODULE_CACHE_PATH="$work/cache"
    export HOME TMPDIR CLANG_MODULE_CACHE_PATH
    sdk=$(xcrun --no-cache --sdk macosx --show-sdk-path)
    xcrun --no-cache --sdk macosx swiftc \
        -sdk "$sdk" -target arm64-apple-macos13.0 \
        -module-cache-path "$work/cache" -I "$work/interop" \
        "$pkg/InsiScoreApp.swift" "$pkg/InsiScorePanel.swift" "$pkg/NativeScoreInput.swift" \
        "$work/interop/score.o" -o "$exe"
    test "$(xcrun lipo -archs "$exe")" = arm64
    xcrun nm -U "$exe" | grep '[[:space:]]_insi_score_v0$'
    shasum -a 256 "$exe"
    complete=1
    printf 'Headless build only: %s\n' "$app"
)
```

This command does not launch the app, install it, request certificates,
or run a signing command. It keeps a successful build in its named
scratch folder. Missing or wrong object bytes stop the build. No compiled
objects or app bundles belong in this directory.

## Original headless build

- The exact source and baseline object linked headlessly on Apple
  Silicon with Xcode 27.3 and the macOS 27.3 SDK. The `macos13.0`
  target is a deployment setting, not a test on macOS 13.
- The linked executable contained all 32 original Insi-generated
  instruction bytes at `_insi_score_v0`. The tested executable SHA-256
  was `e48f68cdb4a786b272f05540d22f50c8a2fb26a662a20cc72e3ddc229342af3a`
  (provenance, not an expectation for all toolchain versions or paths).
- The app executable and plist totaled **256,367 bytes** in that test.
  The bundle occupied **256 KiB** on that filesystem. Neither number
  measures memory, launch speed, or installed size.
- The separate non-UI input check passed **15 cases**, including
  signed `Int32` limits, Unicode minus, oversized, decimal and comma
  rejection. The numerical object was previously tested from a
  separate Swift command-line harness; the preview's UI was not driven.
- No application window, visual layout, pointer/keyboard interaction,
  VoiceOver, dark mode, or Liquid Glass/fallback appearance was checked
  at runtime. Static review only: one leading rail, a 360×320 window
  minimum, 24pt insets, a standard labeled field, and a scroll container.
- A generic SwiftUI panel/input typecheck on the iOS simulator SDK
  is not an iOS object, linked app, simulator run or device test.
  No iOS project, packaging, notarization, or release is supplied.

## Native accessibility check

On Apple Silicon (macOS 27.3.1, Xcode and macOS SDK 27.3), the
preview ran without taking the foreground. The macOS accessibility tree
exposed **Integer** both before entry and with content in the field;
the placeholder remained an example, not its only identifiable text.

Nine application scenarios passed: the empty state, four valid inputs
(160, a Unicode minus, and both signed 32-bit endpoints), three invalid
inputs (decimal, comma-separated, and too large), and submission with
Return. Invalid input disabled Calculate and cleared any old result.
The window remained legible at its observed 360 × 352 pt minimum
including the title bar. The original and updated executables retained
the same 32 InsiLang scorer instruction bytes.

The updated executable and plist total 257,727 logical bytes (2,064
bytes more than the same-day baseline) and still occupy 256 KiB on
this Mac. This is not a RAM or launch-time measurement. VoiceOver,
visual contrast/transparency fallback, iPhone, and release packaging
were not tested.

## Pure InsiLang input parser foundation

The [candidate parser](input.insi) validates a signed 32-bit score input
without using Swift. It returns a distinct invalid sentinel, checks the
64-byte raw UTF-8 bound before trimming, strictly decodes UTF-8, accepts
a leading ASCII plus or minus or Unicode minus sign, checks every
decimal digit and rejects overflow. Its explicit whitespace set matches a complete scalar enumeration of
Foundation's `CharacterSet.whitespacesAndNewlines` on macOS 27.3.1.
It includes U+200B, which is not in the Unicode White_Space set. Other
macOS versions should repeat the reference check.

The [single-field entry](input-entry.insi) translates the result into
one canonical decimal line or `invalid` and can be compiled to the
existing macOS ARM64 callable `_insi_run` object. Use the documented
[callable workspace convention](../../compiler/targets/apple.md#calling-a-compiled-program)
with a private zero-filled, aligned 2 MiB workspace and at most 64
input bytes. The Apple host will own the UTF-8 byte copy, window, state
and accessibility controls. Do not expose arbitrary OS selectors or
guest capabilities.

The [pure corpus adapter](input-corpus.insi) and [inert reference
fixtures](input.cases) cover 4,099 distinct byte inputs, 2,373 accepted
and 1,726 rejected. Each non-comment fixture line has exactly two
space-separated base64 fields, bounded corpus input and expected full
stdout. Build the corpus source as below, using an already verified
native InsiLang compiler on Linux:

```sh
cat stdlib/native/io.insi stdlib/native/utf8.insi stdlib/native/utf8_text.insi \
    examples/macos-score-preview/input.insi \
    examples/macos-score-preview/input-corpus.insi > "$work/corpus.insi"
"$work/insic-linux-x64" < "$work/corpus.insi" > "$work/corpus"
chmod 700 "$work/corpus"
while read -r data expected; do
    case "$data" in '#') continue;; esac
    printf '%s' "$data" | base64 -d > "$work/corpus.input"
    printf '%s' "$expected" | base64 -d > "$work/corpus.expected"
    "$work/corpus" < "$work/corpus.input" > "$work/corpus.actual"
    cmp "$work/corpus.expected" "$work/corpus.actual"
done < examples/macos-score-preview/input.cases
```

The native Linux and WASI corpus results matched an independent
decimal/Unicode oracle byte for byte, including six malformed corpus
refusals on each target. The single-field entry passed 15 boundary and
invalid-input cases on both targets. The macOS
ARM64 parser object was emitted (11,584 bytes, `_insi_run` and `_start`
exports). Both the native callable ABI probe and the separate native
corpus executable were linked and run on Apple Silicon macOS 27.3.1,
SDK 27.3 and deployment target macOS 13.0. All 4,099 cases matched the
original Swift Foundation parser byte for byte; all six malformed corpus
refusals passed. The original decoder comparison preserved BOM and
rejected malformed UTF-8 before constructing the Swift reference input. No other
language source or generated executable is added by this candidate.

The preview still uses its verified Swift UI and parser until the
replacement implements and tests native controls, input state,
submission, accessibility, layout and platform visual behavior.

The [fixed ABI probe generator](appkit-abi-probe.insi) is the next native
host foundation. It emits a small ARM64 Mach-O object with only fixed
public Objective-C runtime calls, a private bounded workspace, a call
to the parser object's `_insi_run` export and explicit cleanup.
It uses the fixed class `NSString` and the public selectors
`stringWithUTF8String:`, `lengthOfBytesUsingEncoding:` and
`UTF8String` to copy a known three-byte string into the parser's
workspace and checks the expected result. It neither creates a window
nor executes any guest-supplied selector.

Generate this probe using the verified Linux compiler and the native
Apple object writer:

```sh
cat stdlib/native/io.insi stdlib/native/binary.insi compiler/targets/apple.insi \
    examples/macos-score-preview/appkit-abi-probe.insi > "$work/abi-probe.insi"
"$work/insic-linux-x64" < "$work/abi-probe.insi" > "$work/abi-probe"
chmod 700 "$work/abi-probe"
"$work/abi-probe" </dev/null > "$work/abi-probe.o"
```

On an authorized Mac, after compiling the parser entry to the Apple
ARM64 object `input.o`, the intended link and execution check is:

```sh
xcrun --sdk macosx clang -arch arm64 -mmacosx-version-min=13.0 \
    abi-probe.o input.o -framework Foundation -framework AppKit -lobjc -o abi-probe
./abi-probe
```

The generator has reproduced its object byte-for-byte on Linux, and
the object header, all 12 branch relocations and every executed
instruction were structurally checked with LLVM disassembly. The corrected parser and ABI probe were then linked and executed with
Foundation and AppKit on Apple Silicon macOS 27.3.1, returning status
zero. This verifies object generation and the narrow callable bridge,
not a functioning AppKit window; future native controls,
typed floating-point ABI calls, callbacks, state, accessibility and
native Liquid Glass are separately gated.
