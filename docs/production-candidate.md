# Linux x86-64 production candidate

**Pilot scope:** The portable compiler and a single-file Linux x86-64
command-line program. This is a runnable, versioned installation contract,
not a generally available release or a support promise for the whole
language. Its identity is `linux-x86_64-portable-v32`.
The version names this interface and manifest, not a language-wide ABI.
Version 32 pins verified read-only vector observation with payload-free nominal enum results, retaining checked nominal types and every existing ownership restriction.
Version 30 pins the checked read-only vector observation in typed Boolean functions,
retaining explicit provenance, nonescaping results and existing ownership restrictions.
Version 28 pins the compact checked positive-literal signed division and remainder lowering for portable Linux x86-64. The original evaluation, overflow, memory and input bounds remain.
Version 27 pins explicit multi-parameter read-only vector borrows. The
legacy single-parameter spellings and existing move restrictions remain.
Version 23 pins the verified checked scalar selection and call lowering on
Linux x86-64, retaining the same logical call and stack guards.
Version 22 adds bounded, read-only process arguments to the portable
Linux x86-64 compiler. The stdin and output ABI is unchanged. It retains
the restricted read-only integer-vector call borrows from v21,
the explicit owned-return contract from v20, nonescaping scalar
observations from v19, terminal-branch moves and scoped provenance from
earlier versions. These are scoped contracts, not a general borrow checker.
Versions 1 through 21 remain available at their earlier pinned source
revisions; install each version into a separate prefix if needed.

## Install and run

On Linux x86-64, use Bash, Git and GNU coreutils including `basenc`.
Use a complete checkout obtained from the canonical public Insimen/InsiLang
repository. Select a reviewed
commit that contains this installer, and copy its **full** commit SHA
from that trusted source. Do not use a branch name or a pin obtained
from the same untrusted archive as the installer.

Replace `REVIEWED_COMMIT` with that exact 40-character value. The destination
must not yet exist; its parent must exist and be writable. Choose a path
on a filesystem that allows executing programs.

```sh
bash tools/release/install-linux-x64.sh --commit REVIEWED_COMMIT --prefix "$HOME/insi-linux-v32"
```

This command needs no network, administrator rights, package manager,
extra compiler, or WASI runtime. It does not change the checkout or PATH.
An incomplete clone that lacks required local objects is rejected; it
does not silently fetch. A changed working file is not a different
commit: the installer builds the explicit files pinned in Git and
rejects a version of the installer that differs from the pinned file.

Build and run the included program with the installed tools:

```sh
"$HOME/insi-linux-v32/bin/insi-build" --out ./hello "$HOME/insi-linux-v32/share/insilang/hello.insi"
./hello
```

Expect `Hello, InsiLang!`. Replace the final source argument with your own
single-file program. It already receives the included I/O helpers.
For explicitly selected modules or a custom source unit, the installed
`bin/insic` still accepts concatenated source on stdin and emits a
Linux executable on stdout. The pre-existing
[module and package guide](../compiler/modules/README.md) covers a separate
build path; its tooling is not part of this small install.

## What is pinned

- The installer uses the caller's verified Git commit, the committed
  seed manifest, and the SHA-256 digest fixed for this contract. It
  rejects a different seed before execution, then checks that rebuilding
  and self-rebuilding produce the exact same pinned bytes. The native
  language fixture and the installed build command must both run and
  match their exact expected output before the prefix is published.
- The package contains six files: the compiler, build command,
  I/O source, Hello source, `RELEASE` receipt, and `SHA256SUMS`.
  Receipt format 1 records the commit, profile, host, contract, and
  compiler digest. The manifest contains relative paths covering every
  other file. It does not include machine names, timestamps, or
  installation paths. Verify it with
  `(cd "$HOME/insi-linux-v32" && sha256sum --check --strict SHA256SUMS)`.
- Compare to the pin and manifest from a separately trusted source.
  A local checksum file is an integrity check, not a publisher's
  signature. This adds no signing key, release attestation or download
  origin outside the trusted checkout.
- To roll back, keep the earlier reviewed installation and select its
  full path in your job or service. Install every new candidate into
  a different prefix; the tools never replace an existing destination.
  The prefix is user-local and relocatable as a unit. Do not share a
  writable production prefix across trust boundaries.

For a separate operator path to switch between intact, verified prefixes,
see [staged selection and rollback](linux-x64-staged-rollout.md).

## Scope and acceptance

| Area | Current position |
| --- | --- |
| Linux x86-64 portable CLI and bounded batch jobs | Pilot candidate. Stdin/stdout, exact smoke output, self-rebuild, no-clobber, versioned receipt, deterministic package, and rollback by selecting the previous prefix. |
| Linux ARM64, macOS, Windows, WASI | Separate target evidence in the [release verifier](../tools/release/README.md). This installer provides no native support guarantee for them. |
| Web services, mobile devices, GPU and hosted inference | Separate acceptance. An object/binary build or tiny fixture does not establish capacity, SLOs, safety, signing or production behavior. |

The installed compiler keeps upstream limits: one source unit up to
65,536 bytes including the helper source, and up to 1 MiB of output.
Compilation failures leave no executable at the output path; the build
wrapper exits 2 for a rejected compile or destination. The wrapper
does not sandbox generated executables. Only run trusted programs with
appropriate operating-system privileges and limits.

Before calling this generally available, assign a named maintainer, confirm distribution
terms, publish a signed tag or independently verified provenance, and
record the supported OS/kernel matrix, regression evidence, and a
real workload's capacity/SLO and rollback results. An operator needs
a support route and a security reporting/response policy. The existing
target artifacts and test history do not meet those gates by themselves.

Run the maintained installed-package checks from a clean candidate
checkout:

```sh
bash tools/release/test-install-linux-x64.sh
```

The checks build two isolated local checkouts, compare the whole package
and a freshly compiled example byte for byte, and verify relocation,
pin mismatch, failed compilation, checksum mismatch and no-clobber
behavior. They publish no release. The broader native/cross-target
check remains `bash tools/release/test.sh`.
