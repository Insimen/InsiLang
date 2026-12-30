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

Run the relevant checks described by the component's README and the
[workflows](.github/workflows). Record the commit, architecture, runner,
commands, results and any skipped tests. Distinguish cross-compilation
from actual execution. Do not commit generated build outputs, credentials
or production data.

## Review

Submit changes as a pull request. Maintainers review correctness,
security, resource consumption, compatibility and licensing before merge.
A successful CI run is not a guarantee of production readiness.

Be respectful and keep discussions focused on the work. Do not disclose
security vulnerabilities in public issues; see [SECURITY.md](SECURITY.md).

## License

By submitting a contribution, you confirm that you have the right to
submit it and agree that your contribution is licensed under the
[Apache License 2.0](LICENSE), unless an existing file explicitly uses a
compatible third-party license. Include attribution and provenance for
third-party material. Do not submit proprietary or confidential code
without permission.
