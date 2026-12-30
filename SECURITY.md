# Security policy

InsiLang is under active development. No stable support window or
security response SLA has been announced. Reports for the current
`main` branch are welcome. Include the exact commit and target.

## Report a vulnerability privately

When GitHub private vulnerability reporting is available, use
[Security advisories](https://github.com/Insimen/InsiLang-Open/security/advisories)
and select **Report a vulnerability**. Do not post exploit details,
credentials or affected user data in a public issue or pull request.

Include a minimal reproducer using synthetic data, expected and actual
behavior, the affected compiler/runtime profile, target architecture,
resource limits and the security impact. If a report includes sensitive
details, share them only through the private reporting channel.

Please allow the maintainers time to investigate and coordinate a fix
before publishing details. We will assess reports and share updates
through the reporting channel.

## Scope and verification

The compiler, standard library, runtime, sample applications, build
tools and repository workflows are in scope. Test only systems you own or
have permission to test. A passing test, seed checksum or reproducible
build is not independent proof of safety. Do not treat unverified targets
or experimental paths as hardened production deployments.
