# Windows x64 compiler

The [Windows runtime and PE writer](windows.insi) link the
[shared compiler](../core.insi) to the [x64 generator](x64.insi) at
source level. The result is a PE32+ console program. It uses five
functions from KERNEL32.dll and has no C runtime, assembler or linker
dependency.

## Create the first Windows executable

If you already have a trusted Windows build, skip to the next section.
For the first build, use the verified Linux x86-64
[InsiLang compiler](README.md#build-all-formats-from-the-earlier-linux-compiler) in the same
terminal, from the repository root. Keep the files in this order.

```sh
compiler/build-source insic.exe "$work/insic" > "$work/windows.insi"
"$work/insic" < "$work/windows.insi" > "$work/to-windows"
chmod 700 "$work/to-windows"
"$work/to-windows" < "$work/windows.insi" > "$work/insic.exe"
```

The first compilation builds a Linux program that emits Windows files.
The second uses that program to compile its source into a Windows
executable. Transfer `insic.exe` and the matching checkout to Windows.

## Rebuild on Windows

You can also start directly from the [Windows seed](../seeds/insic.exe.hex).
In a clean checkout, use Windows Command Prompt and compare the hash to
[the manifest](../seeds/SHA256SUMS) before running the executable.

```text
certutil -decodehex compiler\seeds\insic.exe.hex insic.exe 12
certutil -hashfile insic.exe SHA256
```

Place `insic.exe` in a fresh checkout. Use Windows Command Prompt
(`cmd.exe`) at the repository root for binary-safe redirection. Older
PowerShell versions may re-encode binary output. Stop on any failure.
Use new output names because redirection truncates existing files. Assemble
the source in Git Bash with the verified native Windows seed before switching
to Command Prompt for the compile commands.

```sh
compiler/build-source insic.exe ./insic.exe > windows.insi
```

```text
insic.exe < windows.insi > stage1.exe
fc /b insic.exe stage1.exe
stage1.exe < windows.insi > stage2.exe
fc /b stage1.exe stage2.exe
stage2.exe < compiler\tests\language.insi > language.exe
language.exe < NUL
copy /b stdlib\native\io.insi+examples\selfhost\sum.insi sum.insi
stage2.exe < sum.insi > sum.exe
sum.exe < examples\selfhost\numbers.txt
```

Both binary comparisons should find no differences. The programs print
`OK` and `42`. The compiler itself reads stdin to EOF, writes a PE file
on stdout and reports diagnostics on stderr. Always check the exit status
before running a newly generated file.

## Native verification

The Windows Server 2025 x64 job (historical CI run 52005739983)
verifies the seed, rebuilds twice in Command Prompt and checks both
executables with `fc /b`. It runs the language and library programs and
compares raw binary I/O, including embedded zeros and signed integer
limits. Every compiler stage runs as a Windows executable.

## Cross back to Linux

To produce the Linux compiler on Windows, assemble its source in Git Bash,
then return to the same Command Prompt.

```sh
compiler/build-source insic-linux-x64 ./stage2.exe > linux.insi
```

```text
stage2.exe < linux.insi > to-linux.exe
to-linux.exe < linux.insi > from-windows
certutil -hashfile from-windows SHA256
```

Compare the hash to the `insic-linux-x64` entry in the manifest before
transferring the result to Linux x86-64.

## Executable layout

The image has a fixed base of `0x400000`, requires that address to be
available and does not support address randomization. The first 4 KiB
contain the headers. The read-only executable section starts at file
offset and RVA 4096. Its first 601 bytes provide entry and checked
primitives. The writable, non-executable section contains the import
tables and zero-filled storage through `0x800000`. The compiler emits
512-byte file alignment, 4 KiB section alignment and a zero timestamp.

The runtime uses GetStdHandle, ReadFile, WriteFile, GetLastError and
ExitProcess. It reserves Win64 argument space, aligns the stack for
system calls and keeps the initial stack pointer at `0x610010` for
error paths. The compiler's internal calling convention and byte, vector,
scratch and output limits match the [Linux x64 layout](../native.md).
Use redirected files or pipes for binary I/O. The program does not
provide a graphical interface or Windows exception unwinding.
