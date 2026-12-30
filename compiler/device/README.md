# Native device tests

The native workflow (historical CI run 52005739983)
checked Windows, macOS, and ARM64 Linux. Both ARM64 ELF compilers rebuilt themselves
twice on Linux. On a Mac, the [Apple Silicon probe](apple-probe.insi) called the
original buffer functions for both ELF targets and iOS. All three produced complete
matching compiler files. The iPhoneOS SDK linked and packaged an unsigned development
app.

**Physical Android and iOS runs are still pending.** Record the OS,
device model, source revision, seed hashes and comparison results when
running the checks below. Use only trusted inputs and a development
device authorized for testing. Keep signing credentials local.

Download **InsiLang-devices** from the artifacts of a successful
[native workflow run](https://github.com/Insimen/InsiLang-Open/actions/workflows/native.yml).
Extract it and work from the directory containing `REVISION`. Verify
the files with `shasum -a 256 -c SHA256SUMS` on macOS or
`sha256sum --check SHA256SUMS` on Linux. The kit contains the Xcode
project and objects for local signing. No signing identity is included.

## Android arm64-v8a

The terminal compiler is a static PIE executable. The second test calls
`insi_run` in a shared library through Android's own dynamic loader.
The [client generator](android-check.insi) is an InsiLang program.
Its 1,728-byte output uses `/system/bin/linker64`, an ELF import of
`libinsi.so` and a single relocation for the entry point. The client
and library have 16 KiB load segment alignment.

### Prepare the files

If using the prebuilt kit, run these commands from its root in Bash.

```sh
set -euo pipefail
work=$(mktemp -d)
cp bin/insic-arm64 bin/libinsi.so bin/android-check source/arm64.insi source/android.insi "$work/"
```

To build from source instead, continue in the
[modular Linux build session](../targets/README.md#build-all-formats-from-the-earlier-linux-compiler)
with the seven targets in `$work`. Create the client in that directory.

```sh
cat stdlib/native/binary.insi stdlib/native/io.insi compiler/targets/elf-arm64.insi compiler/device/android-check.insi |
    "$work/insic-linux-x64" > "$work/build-android-check"
chmod 700 "$work/build-android-check"
"$work/build-android-check" < /dev/null > "$work/android-check"
```

For either method, stay at the root and check the files against the
trusted [seed manifest](../seeds/SHA256SUMS). On macOS substitute
`shasum -a 256 -c -` for `sha256sum --check`.

```sh
grep -E '  (insic-arm64|libinsi\.so)$' compiler/seeds/SHA256SUMS | (cd "$work" && sha256sum --check)
echo '6edde447418be6b323787977869389acd9476ba715a73d4d3443d54eb30e9c5c  android-check' | (cd "$work" && sha256sum --check)
cat stdlib/*.insi stdlib/native/*.insi compiler/tests/library.insi > "$work/library.insi"
cp examples/json_exchange/request_normal.json "$work/"
```

### Run on one authorized physical USB device

Use Android SDK Platform Tools with USB debugging enabled. The `-d`
option selects the USB device. Confirm the device identity and ABI.
Create a fresh directory to avoid overwriting prior results. Use the
same terminal for every step.

```sh
adb -d shell getprop ro.product.model
adb -d shell getprop ro.build.version.release
test "$(adb -d shell getprop ro.product.cpu.abi | tr -d '\r')" = arm64-v8a
remote=$(adb -d shell mktemp -d /data/local/tmp/insi.XXXXXXXX | tr -d '\r')
test -n "$remote"
adb -d push "$work/insic-arm64" "$work/arm64.insi" "$work/libinsi.so" "$work/android.insi" "$work/android-check" "$work/library.insi" "$work/request_normal.json" "$remote/"
```

First rebuild the command twice. Use the second build to compile and
run the combined library test on the device.

```sh
adb -d shell "cd '$remote' && chmod 700 insic-arm64 android-check &&
  ./insic-arm64 < arm64.insi > stage1 && cmp insic-arm64 stage1 &&
  chmod 700 stage1 && ./stage1 < arm64.insi > stage2 && cmp stage1 stage2 &&
  chmod 700 stage2 && ./stage2 < library.insi > library &&
  chmod 700 library && ./library < request_normal.json > result &&
  grep -Fx 'Library checks passed = 50' result && sha256sum insic-arm64 stage1 stage2"
```

Next rebuild the shared library, load the new copy from a separate
directory in a fresh process and repeat the comparison.

```sh
adb -d shell "cd '$remote' && mkdir rebuilt &&
  LD_LIBRARY_PATH='$remote' ./android-check < android.insi > rebuilt/libinsi.so &&
  cmp libinsi.so rebuilt/libinsi.so &&
  LD_LIBRARY_PATH='$remote/rebuilt' ./android-check < android.insi > stage2.so &&
  cmp rebuilt/libinsi.so stage2.so && sha256sum libinsi.so rebuilt/libinsi.so stage2.so"
```

Both commands must exit successfully. Require three matching hashes
within each group and the exact library success line. A loader error or
a device policy that prevents execution leaves the test incomplete.
The shared library has no JNI layer. An Android app can package it as a
native dependency and use the [buffer ABI](../targets/arm64.md#native-application-library).

## iPhone and iPad

Follow the [physical iOS test](ios-check.md). The kit includes the three
objects in `ios/InsiObjects`. The [Xcode project](ios/InsiCheck.xcodeproj/project.pbxproj)
has no application source in any other language. It must be signed for
the paired device. The app recompiles the bundled source and compares
all output bytes in memory. Running a newly produced iOS object requires
a new link, signature and installation.
