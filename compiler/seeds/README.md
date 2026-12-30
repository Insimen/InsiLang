# Target seeds

Choose the seed for your platform from a trusted checkout. Each full line encodes 32
bytes in lowercase hexadecimal. Decode the file first, then check the result against
[SHA256SUMS](SHA256SUMS).

| File | Use |
| --- | --- |
| [insic-linux-x64.hex](insic-linux-x64.hex) | Modular compiler for Linux x86-64 |
| [insic.exe.hex](insic.exe.hex) | Windows x64 console executable |
| [insic-arm64.hex](insic-arm64.hex) | Linux or Android ARM64 command |
| [libinsi.so.hex](libinsi.so.hex) | ARM64 shared library with `insi_run` |
| [insic-macos.o.hex](insic-macos.o.hex) | macOS Apple Silicon object with a command entry and a callable entry |
| [insic-ios.o.hex](insic-ios.o.hex) | iOS device object with a callable entry |
| [insic.wasm.hex](insic.wasm.hex) | WebAssembly command for WASI Preview 1 |

See [source order, testing scope and reproducible builds](../targets/README.md).
All seven artifacts can also be regenerated from the earlier Linux
[compiler](../insic.insi) and the current InsiLang sources. No target
compiler reads its own executable while compiling source.
