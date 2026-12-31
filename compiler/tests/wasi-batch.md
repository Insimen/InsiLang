# Direct WASI regression replay

The test guests and compiler are written in InsiLang. Each fixture is a fixed,
independently verified input and expected result, not an oracle program.
The supplied WASI runner starts a separate guest for each case or transcript.
Exit status, output and diagnostics are checked against the fixture.

Run the protocol suites with the supplied runner:

```sh
bash compiler/tests/test-websocket-handshake.sh "$WASI_RUNNER" "$INSIC_WASM"
bash compiler/tests/test-websocket.sh "$WASI_RUNNER" "$INSIC_WASM"
bash compiler/tests/test-websocket-upgrade.sh "$WASI_RUNNER" "$INSIC_WASM"
```

The release check also compiles the [guest isolation test](wasi-guest-isolation.insi).
It verifies that successive calls start with clean state, including successful
calls separated by expected failures. Direct execution replaces the previous
optional in-process batch helper. An independent external host can still
perform additional conformance checks; it is not part of the language source.
