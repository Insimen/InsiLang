# Native compiler bootstrap sources

These are the packed, portable-sized InsiLang server compiler sources from
commit `93b3afb82ea90488e9531cef98146e52b731db5f` (portable contract v8).
They are fixed stage-zero sources, not the current compiler implementation.
Each is at most 65,536 bytes and its SHA-256 digest is recorded in SHA256SUMS.
Use a verified compatible portable seed to compile them, then use the
resulting portable-runtime cross-compiler to compile the snapshot again.
The native-runtime stage is the one that accepts the current wider source.
An ARM64 raw body needs the appropriate native command packager and, on
macOS, the system linker.

The snapshots are source, not executable binaries. To reproduce them from
the recorded commit, run its build-source script with its verified seed
for each target. Do not automatically regenerate them from a larger compiler.
A replacement bootstrap needs separate source-equivalence and self-hosting
tests. A new compiler feature used by the current compiler source must also
be understood by the preceding bootstrap stage.
