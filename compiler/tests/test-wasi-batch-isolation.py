#!/usr/bin/env python3
"""Compare exact direct/batch behavior and prove every guest starts fresh."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
from wasi_batch import invoke_cases

SOURCE = b"""fn main(n)
    let clean=get(123)
    let touched=put(123,12345)
    if clean
        fail "Guest state leaked."
    else
        if n==0
            fail "Expected failure."
        else
            let sent=send(0,read(0))
            1
"""
INPUTS = [b"A", b"", b"B", b"", b"C"]
EXPECTED = [(0, b"A", b""), (2, b"", b"Expected failure.\n"),
            (0, b"B", b""), (2, b"", b"Expected failure.\n"), (0, b"C", b"")]


def main():
    if len(sys.argv) != 3:
        raise SystemExit("usage: test-wasi-batch-isolation.py WASI_RUNNER INSIC_WASM")
    compiler = sys.argv[1:]
    env = dict(os.environ, NODE_NO_WARNINGS="1")
    result = subprocess.run(compiler, input=SOURCE, capture_output=True,
                            timeout=30, env=env)
    if result.returncode or result.stderr:
        raise AssertionError(("Could not compile the test guest.", result))
    with tempfile.TemporaryDirectory(prefix="insi-batch-isolation-") as tmp:
        guest = Path(tmp) / "guest.wasm"
        guest.write_bytes(result.stdout)
        command = [compiler[0], str(guest)]
        for mode in (False, True):
            actual = [(r.returncode, r.stdout, r.stderr)
                      for r in invoke_cases(command, INPUTS, in_process=mode)]
            if actual != EXPECTED:
                raise AssertionError(("WASI guest state or I/O differs.", mode, actual))
    print("PASS: batched/direct WASI guest isolation and exact status/stdout/stderr.")


if __name__ == "__main__":
    main()
