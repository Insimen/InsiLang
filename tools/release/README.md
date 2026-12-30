# Portable verification and release readiness

Verify artifacts from a trusted Linux x86-64 or ARM64 checkout with Bash and GNU
coreutils, including `basenc`. The temporary filesystem must allow execution. This
command does not install, publish, contact a registry, use the network, download
compiler dependencies, or need elevated permission. Bash runs the checks; InsiLang
implements the compiler and backends.

For the separate, versioned Linux x86-64 pilot install and support gates,
see the [production candidate guide](../../docs/production-candidate.md).

```sh
bash tools/release/check.sh
# Keep a new local bundle after all checks pass:
bash tools/release/check.sh --out ./insi-verified
# Require actual WASI guest execution, not just successful cross-compilation:
INSI_WASI_RUNNER=wasmedge bash tools/release/check.sh --require-wasi
```

`--out` never overwrites an existing file, directory or symbolic link.
Only the seven decoded/rebuilt compiler artifacts plus a sorted
`SHA256SUMS` manifest go into the bundle. Each file can be checked with
`(cd insi-verified && sha256sum --check --strict SHA256SUMS)`.
The manifest contains relative filenames only: no host, output directory
or build timestamp. Copies of a release candidate from different hosts
can therefore be compared byte for byte. Compare actual files in addition
to the manifest when both bundles are local.

## What a pass means

1. The command decodes only the host compiler seed. It verifies its exact
   digest against [the checkout's manifest](../../compiler/seeds/SHA256SUMS)
   before executing it.
2. On that host it compiles the shared frontend plus the documented source
   order for each of the seven [targets](../../compiler/targets/README.md).
   It rebuilds each target compiler twice, compares the bytes, and checks
   the pinned digest. A mismatch exits nonzero and produces no output
   bundle. Cross-builds alone never count as execution on those targets.
3. The rebuilt native compiler rebuilds itself, compiles the existing
   [language check](../../compiler/tests/language.insi), and runs it. The
   output must be exactly `OK` followed by a newline.
4. If a compatible `wasmedge`, `wasmtime` or explicit
   `INSI_WASI_RUNNER` is available, the actual WASI compiler similarly
   rebuilds itself inside WASI, then compiles and runs the same guest
   language check. The runner interface is one executable and one module
   path; stdin and stdout are passed through. Do not set a string
   containing shell flags. Use a local wrapper if flags are needed.
   Without a runner, the default reports **SKIP**, while `--require-wasi`
   fails instead of silently downgrading coverage.

A known digest checks identity against the trusted checkout; it is **not**
a signature, independent proof of seed origin, or a statement about the
safety or performance of arbitrary compiled programs. No private signing
material, upload, credentials, or GitHub release is required or used.

## Platform evidence levels

| Target | Evidence collected by this command | Additional acceptance gate |
| --- | --- | --- |
| Linux x86-64 | Rebuilt on either Linux host; guest language and self-rebuild really run when host is x86-64 | Run the repository's complete [native suite](../../.github/workflows/native.yml) for broader regression coverage. |
| Linux ARM64 | Same logic, but native execution only on an ARM64 host | A Linux x86-64 cross-build is not a native ARM64 result. Record which hardware ran it. |
| WASI Preview 1 | Always rebuilt; guest executes only when a compatible runner is present | Record runner and version. Browser JS/Wasm, DOM, or UI integration is not tested here. |
| Windows x64 / macOS ARM64 | PE executable / Mach-O object rebuilt only | Run the host-specific CI tests and linker steps for the candidate revision. |
| Android ARM64 / iOS ARM64 | Android shared library / iOS Mach-O device object rebuilt only | Use the [physical-device kit](../../compiler/device/README.md), capture loader / signed-app results, OS and CPU. A built object or simulator does not qualify as a physical-device result. |

The documented host run (historical CI run 52005739983)
is historical evidence, not an automatic pass on a new revision. The
[HTTP/browser examples](../../examples/browser/README.md) parse responses
and navigate links; they do not supply a general GUI or JavaScript browser.
[Native service tests](../../examples/service/README.md) are separate from
this compiler release check and do not certify a production deployment.

## Compatibility and candidate checklist

This check does not declare a stable version or grant a platform support
promise. Until the first explicitly tagged compatibility contract:

- Include the exact commit, seed manifest, compiler profile (portable or
  server), host/runtime, command, and actual test results with every
  candidate. Do not label untested native, UI or device paths as passing.
- Check observable syntax, source limits, error behavior, byte I/O and
  exit codes against committed fixtures; pin the fixtures reviewed for a
  candidate. Reject unintentional changes. Deliberate incompatible changes
  require an explicit migration note and new expected fixtures.
- Require two isolated paths producing identical compiler bundles and a
  passing native test on every platform advertised as natively tested.
  Record WASI and physical-device results separately.
- Record known limitations, diagnostics, package sizes, and a restore path
  to the previous named candidate; preserve previously verified artifacts.
  No required runtime/GPU, signature, notarization, installer, package
  index, or public release is implied by a local candidate.

To run the local tool regression suite, use `bash tools/release/test.sh`
(or `bash tools/release/test.sh --require-wasi`). It builds into two
independent temporary roots, compares all eight files and checks failure
paths without touching a previous bundle.

See [getting started](../../docs/getting-started.md) for application builds.
