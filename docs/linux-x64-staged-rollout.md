# Staged selection and rollback on Linux x86-64

This is an offline operator tool for the
[portable install candidate](production-candidate.md), contract
`linux-x86_64-portable-v32`. It changes a dedicated, user-local selection
record. It does not install over an existing prefix, switch system links,
restart a process or deploy an application.

## Select a tested candidate

Keep the original installation and build the candidate in a **different**
versioned prefix. The v32 selector accepts only the v32 compiler digest. Keep earlier installers and their selection state separate; switch by explicit prefix if crossing contracts. From an already trusted checkout, use the same installer
for each pin and verify its output. Record and retain the known-good
SHA-256 of each prefix's `SHA256SUMS` at that point; use the expected
digest from your trusted verification record, not a digest taken later
from an untrusted directory. `sha256sum < PREFIX/SHA256SUMS` prints it.

Use real directories under your control. A dedicated state path is
separate from both installations, has an existing parent, and must not
already exist at initialization. Names may contain spaces but not line
breaks. Replace both digest placeholders before running:

```sh
selector=tools/release/select-linux-x64.sh
state="$HOME/insi-local-selection"
bash "$selector" init --state "$state" --prefix "$HOME/insi-a" --manifest-sha256 VERIFIED_A_MANIFEST_SHA256
bash "$selector" activate --state "$state" --prefix "$HOME/insi-b" --manifest-sha256 VERIFIED_B_MANIFEST_SHA256
selected=$(bash "$selector" current --state "$state")
"$selected/bin/insi-build" --version
```

Initialization verifies A. Activation re-verifies both the old and new
prefixes and runs the actual installed compiler/build smoke on both
before it changes any selection. The selector checks the expected
manifest digest and exact paths, all listed file hashes, receipt
structure, portable compiler identity, and exact Hello output from a
newly built executable. Smoke artifacts exist only in private temporary
storage. `current` reads the chosen path; it does not claim to
re-authenticate or execute the prefix every time.

Each successful activation retains one previous selection. The current
and previous paths and manifest pins are written together as one new
record, then renamed on the same filesystem; a concurrent change of
this state takes a nonblocking local lock. Only the dedicated selector
record and temporary selector files are written. An older reader may
finish using its old prefix; the tool never deletes either prefix.

## Roll back

```sh
bash "$selector" rollback --state "$state"
selected=$(bash "$selector" current --state "$state")
```

Rollback re-verifies the previous prefix and runs its smoke, even if the
current candidate cannot run. It clears the one-step fallback only
after that check succeeds. A missing or failed fallback leaves the
selection unchanged. A further upgrade can be staged explicitly later.
The tool won't forcibly clear a stale lock. If an operator confirms no
selector process holds an abandoned lock, remove only the empty
`.change-lock` directory inside this dedicated state directory.

Platforms outside Linux x86-64, other compiler identities, incompatible
versions, concurrent editing of installed prefixes, shared writable
storage and production migration are outside the contract. Use only
operator-owned local paths and keep installations unchanged after
verification. An authenticated publisher signature, project SLO,
data/schema migration rollback, secret handling, or service restart
still needs separate evidence and approval.

## Rehearse without touching a service

```sh
bash tools/release/test-select-linux-x64.sh
```

The drill uses two clean local checkouts, second with a compatible
source-only revision while keeping the compiler binary exact. It installs
both independently, tests failed verification and a correctly checksummed
fixture with wrong runtime output, activates B, then rolls back to A with
B unavailable. Only synthetic work under private temporary paths is
used. It proves local selection/rollback for this exact contract, not an
upgrade across different compiler versions or a live deployment.
