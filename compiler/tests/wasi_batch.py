"""Test-only local invocation helper; the independent Python oracle stays in charge."""
import base64
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile


def invoke_cases(command, inputs, timeout=15, in_process=False):
    """Yield CompletedProcess results in input order. Never retry a failing batch.

    Only an explicitly selected in-process WASI mode changes the execution
    host. If Node is unavailable, retain the supplied generic runner.
    """
    env = dict(os.environ, NODE_NO_WARNINGS="1")
    if not in_process or not shutil.which("node"):
        for data in inputs:
            yield subprocess.run(command, input=data, capture_output=True,
                                 timeout=timeout, env=env)
        return
    if len(command) < 2:
        raise ValueError("In-process WASI requires an explicit runner and WASM file.")
    helper = Path(__file__).with_name("wasi-batch.cjs")
    encoded = [base64.b64encode(data).decode("ascii") for data in inputs]
    with tempfile.TemporaryDirectory(prefix="insi-wasi-batch-") as temp:
        runner = ["node", "--no-warnings", str(helper), str(Path(command[-1]).resolve()), temp]
        batch = subprocess.run(runner, input=json.dumps(encoded).encode(),
                               capture_output=True, timeout=120, env=env)
    if batch.returncode or batch.stderr:
        raise AssertionError(("WASI batch host failed", batch.returncode, batch.stderr))
    actual = json.loads(batch.stdout)
    if not isinstance(actual, list) or len(actual) != len(encoded):
        raise AssertionError("WASI batch returned the wrong number of cases.")
    for result in actual:
        if set(result) != {"exit", "stdout", "stderr"} or type(result["exit"]) is not int:
            raise AssertionError(("Invalid WASI batch result", result))
        yield subprocess.CompletedProcess(
            command, result["exit"], base64.b64decode(result["stdout"], validate=True),
            base64.b64decode(result["stderr"], validate=True))


def oracle_command(argv):
    # Keep arbitrary generic runner arguments intact. Only an explicit
    # leading option selects the batch host.
    in_process = bool(argv and argv[0] == "--in-process-wasi")
    command = argv[1:] if in_process else argv
    if not command:
        raise SystemExit("Supply a local compiled driver and optional runner arguments.")
    return command, in_process
