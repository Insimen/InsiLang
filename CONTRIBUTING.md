# Contributing to InsiLang

InsiLang is developed by Insimen. Contributions to the compiler, standard
library, examples, tests, documentation and developer tools are welcome.

## Start a contribution

- Search existing issues and pull requests first. For a large change,
  describe the problem and proposed approach in an issue before starting.
- Fork the repository and create a branch from the current `main`.
- Keep a pull request focused. Explain what changed, why it matters and
  which targets you tested. Include a reproducer for bug fixes.
- Keep language and compiler implementations in InsiLang; use host
  tooling only where a target or verification step requires it.
- Preserve existing resource limits, bounds checks, failure behavior,
  compatibility fixtures and third-party notices. Propose incompatible
  changes explicitly rather than changing a fixture to hide a failure.

## Verify your changes

Read [Get started](docs/getting-started.md) and the [compiler guide](compiler/README.md).
On a trusted Linux x86-64 or ARM64 checkout with Bash and GNU coreutils:

```sh
bash tools/release/check.sh
```

On a supported Linux checkout, use `tools/format/insi-format --check app.insi`
for a complete InsiLang source file. Exit 1 means formatting differs; exit 2
means the input or operation was refused. See [formatter guidance](tools/format/README.md).

Run the relevant checks described by the component's README and the
[workflow recipes](.github/workflows), directly on the applicable host.
GitHub Actions is disabled for this repository; do not dispatch or rerun
those workflows. For actual WASI execution, use the verification guide's
`--require-wasi` option with an installed supported runtime.

Record the exact commit, host architecture, runtime, commands, results
and any skipped tests. Distinguish cross-compilation from actual
execution. Do not commit generated build outputs, credentials or
production data.

## Review

Submit changes as a pull request. Maintainers review correctness,
security, resource consumption, compatibility and licensing before merge.
The required Direct compiler verification status records the maintainer's
direct checks for that commit. Passing these checks is not a guarantee of
production readiness.

Be respectful and keep discussions focused on the work. Do not disclose
security vulnerabilities in public issues; see [SECURITY.md](SECURITY.md).

## License

By submitting an original contribution, you confirm that you have the right to
submit it and agree to license it under both the [MIT License](LICENSE-MIT)
and the [Apache License 2.0](LICENSE), so recipients may choose either.

Third-party material retains its applicable license. Include its attribution
and provenance, and do not relicense material without the right to do so.
Do not submit proprietary or confidential code without permission.
