# Linux and Android on ARM64

The [AArch64 generator](arm64.insi) emits position-independent
instructions using 16-byte aligned stack slots. It preserves X19 through
X30 across the public entry and leaves X18 untouched. The compiler emits
the same code for both operating systems, with a choice of two containers.
This target requires 64-bit ARM. There is no ARMv7 build.

## Standalone command

The [ELF command](elf-arm64.insi) uses Linux AArch64 read, write and exit
system calls. The static position-independent executable has no dynamic
loader, imported library or relocation. Both load segments are aligned to
16 KiB. Its workspace occupies 2 MiB of zero-filled virtual memory outside
the file. The CLI reads stdin to EOF before running `main(n)`.

From the [full build](README.md#build-all-formats-from-the-earlier-linux-compiler),
transfer `insic-arm64` and `arm64.insi` to an executable directory on
Linux ARM64 or an authorized Android arm64-v8a shell. Alternatively, decode
`compiler/seeds/insic-arm64.hex` and concatenate the four files in the
order in the guide. Verify the decoded seed against the manifest.

```sh
set -eu
chmod 700 insic-arm64
./insic-arm64 < arm64.insi > stage1
cmp insic-arm64 stage1
chmod 700 stage1
./stage1 < arm64.insi > stage2
cmp stage1 stage2
```

For a connected Android development device, use a new test directory
under `/data/local/tmp` with the Android SDK's authorized ADB shell.
Transfer files using `adb push` and compare inside the device shell
or pull the results for comparison. Shared media storage often disallows
execution. Ordinary Android apps should package a native library with the
app and follow the platform's code loading rules.

For the complete [physical Android device procedure](../device/README.md),
transfer both compilers and run the shared library check as well.

## Native application library

The [shared library](android-lib.insi) exposes one symbol, `insi_run`.
It has no imports and requires no other language runtime. Package
`libinsi.so` for arm64-v8a. Supply a private zeroed 2 MiB region aligned
to 16 bytes with up to 65,536 input bytes at its beginning. Pass its
address in X0 and the input length in X1. Use a thread with adequate
stack space for the 1 MiB stack descent guard and frame overhead.

On return a signed X0 value of 0 or greater gives the result length.
A negative value gives an error with `-(X0 + 1)` diagnostic bytes.
Read either result at offset 1,048,576. Clear the whole region between
calls and use a separate region per concurrent invocation. To reproduce
the compiler, provide `android.insi` as input and compare the resulting
ELF file with the loaded library on disk. Treat outputs as data. Loading
new native code in an app is subject to the device and store policies.

## Test the shared entry on native Linux ARM64

The ARM64 Linux job (historical CI run 52005739983)
rebuilt both the executable and shared library twice. It used the same
[client](../device/android-check.insi) intended for Android and explicitly
selected the Linux dynamic loader. With the files prepared by the
[device guide](../device/README.md), run the following on Ubuntu ARM64.

```sh
set -eu
chmod 700 android-check
mkdir rebuilt
/lib/ld-linux-aarch64.so.1 --library-path "$PWD" ./android-check < android.insi > rebuilt/libinsi.so
cmp libinsi.so rebuilt/libinsi.so
/lib/ld-linux-aarch64.so.1 --library-path "$PWD/rebuilt" ./android-check < android.insi > stage2.so
cmp rebuilt/libinsi.so stage2.so
```

The Android check uses the device's own `/system/bin/linker64`. The
Linux run cannot verify Android's loader, kernel policy or application
packaging.
