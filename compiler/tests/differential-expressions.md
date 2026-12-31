# Differential expression conformance

Run the independently generated integer oracle with a verified native
compiler and, optionally, a verified WASI compiler and runner:

```sh
python3 compiler/tests/test-differential-expressions.py ./insic-linux-x64
python3 compiler/tests/test-differential-expressions.py \
  ./insic-linux-x64 ./wasi-run ./insic.wasm
```

Add `--in-process-wasi` to the second command when Node provides its
Preview 1 WASI host. It runs the same cases in fresh WebAssembly instances
within one host process rather than starting a runner for each case. The
generic runner route remains available.

The fixed-seed corpus has 95 nested expression, branch, fold and scoped
allocation cases, including full-width signed 64-bit operands decoded
from runtime input. An independent Python oracle validates exact decimal
results, effect order, skipped operands, faults, and withholding buffered
output. Each batch is compiled twice and the binaries must match byte for
byte. The applications under test consist only of InsiLang. The Python
and JavaScript files are test infrastructure, not application runtime
dependencies. No networking or external comparison workloads are used.
