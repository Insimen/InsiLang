# Batched WASI protocol oracles

The protocol oracles still generate and independently evaluate every case in Python. In optional batch mode, a local Node.js Preview 1 host compiles the **already compiled test guest** once as a WebAssembly module, then instantiates a fresh WASI host and guest for each input. It captures each exit status, stdout and stderr byte-for-byte. Python compares all results with its original independent oracle; a missing case, guest failure, unexpected diagnostic, invalid host response, or timeout fails the test.

The WebSocket handshake runs the same 584 inputs (262 accepted, 322 refused); the structural frame oracle runs the same 2,833 cases in unchanged bounded driver packets. No production compiler/runtime changes, network access or external service are involved. Test inputs are bounded at 65,536 bytes. No guest directory preopens or inherited guest environment are configured. Stdin, stdout and stderr are private, truncated files in a Python-owned temporary directory, removed even after timeout. Direct execution keeps the previous per-case timeout (15 seconds for handshake, 30 for frame packets); the in-process host has a 120-second total timeout.

Run through the original generic runner (default for direct test scripts):

```sh
bash compiler/tests/test-websocket-handshake.sh "$WASI_RUNNER" "$INSIC_WASM"
bash compiler/tests/test-websocket.sh "$WASI_RUNNER" "$INSIC_WASM"
```

Opt into the Node batch host for Python oracle execution only:

```sh
INSI_TEST_WASI_BATCH=1 bash compiler/tests/test-websocket-handshake.sh "$WASI_RUNNER" "$INSIC_WASM"
INSI_TEST_WASI_BATCH=1 bash compiler/tests/test-websocket.sh "$WASI_RUNNER" "$INSIC_WASM"
python3 compiler/tests/test-wasi-batch-isolation.py "$WASI_RUNNER" "$INSIC_WASM"
```

The supplied runner still compiles every guest and executes all shell smoke tests. The local release check defaults to batch mode if Node.js is available; set `INSI_TEST_WASI_BATCH=0` to force the generic runner for protocol oracles. If Node is unavailable the scripts use the original runner. A failing batch is never silently retried by another host.
