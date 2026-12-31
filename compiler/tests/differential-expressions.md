# Differential expression conformance

The [fixture directory](differential-fixtures/) contains 95 fixed-seed
InsiLang expression, branch, fold and scoped allocation cases, grouped in ten
source programs. It includes full-width signed 64-bit inputs, checked
arithmetic, effect order, short-circuiting, and withholding buffered output
on a fault.

An independent mathematical model originally generated and verified the
expected results. They are now frozen as plain tab-separated data. Each row
contains the expected exit status, base64 input bytes, base64 stdout bytes,
and a case label. A dash represents empty input or stdout. Expected stderr
is empty in every case.

Run the direct release check from the repository with an already available
WASI Preview 1 runner:

```sh
INSI_WASI_RUNNER=/path/to/wasi-run bash tools/release/check.sh --require-wasi
```

The check compiles each fixture twice using the current compiler and requires
byte-identical output. It starts a fresh process or WASI instance for every
case, comparing the exit status, full stdout and empty stderr. Per target,
it checks 642 results (143 checked faults) and 20 deterministic compilation
passes. On native and WASI together this is 1,284 results, 286 faults and 40
compilation passes. The programs under test are InsiLang; no Python or
JavaScript oracle is necessary in the repository.
