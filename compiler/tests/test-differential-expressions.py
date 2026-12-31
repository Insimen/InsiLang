#!/usr/bin/env python3
"""Bounded deterministic, independent signed-integer and effects oracle.

The generated applications are InsiLang. Python only generates cases and
computes expected mathematical results; it is not a runtime dependency
of a compiled application. A fixed seed makes each failure reproducible.
Both compilers are explicit inputs; no network access.
"""
import argparse
import base64
import json
import os
from pathlib import Path
import random
import subprocess
import tempfile

MIN = -(1 << 63)
MAX = (1 << 63) - 1
TRACE_MOD = 1_000_000_007
OPS = ("+", "-", "*", "/", "%", "==", "!=", "<", "<=", ">", ">=", "&&", "||")
SMALL_INPUTS = (
    (0, 0, 0), (128, 128, 128), (255, 255, 255),
    (129, 127, 128), (127, 130, 255), (128, 129, 32),
)
WIDE_INPUTS = (
    (MIN, -1, 0), (MIN, 1, 1), (MAX, 1, 127), (MAX, -1, 128),
    (MIN, MAX, 255), (MAX, MAX, 32), (0, 0, 0),
    (2147483648, 4294967296, 2), (-4294967296, 4294967296, 255),
    (-381174923541128459, 1217459281071021973, 7),
)


class Fault(Exception):
    pass


def checked(value):
    if not MIN <= value <= MAX:
        raise Fault("overflow")
    return value


def quotient(a, b):
    if b == 0:
        raise Fault("zero divisor")
    return (-1 if (a < 0) != (b < 0) else 1) * (abs(a) // abs(b))


def operation(op, a, b):
    if op == "+":
        return checked(a + b)
    if op == "-":
        return checked(a - b)
    if op == "*":
        return checked(a * b)
    if op == "/":
        return checked(quotient(a, b))
    if op == "%":
        return a - quotient(a, b) * b
    return int({"==": a == b, "!=": a != b, "<": a < b, "<=": a <= b,
                ">": a > b, ">=": a >= b}[op])


def val(value):
    return ("literal", value)


def var(name):
    return ("variable", name)


def op(code, a, b):
    return ("operation", code, a, b)


def mark(tag, value):
    return ("mark", tag, value)


def call(a, b, c):
    return ("call", a, b, c)


def render(node):
    kind, *args = node
    if kind == "literal":
        return str(args[0])
    if kind == "variable":
        return args[0]
    if kind == "mark":
        return f"note({render(args[1])},{args[0]})"
    if kind == "call":
        return "combine(" + ",".join(map(render, args)) + ")"
    code, a, b = args
    return f"({render(a)} {code} {render(b)})"


def evaluate(node, env, trace):
    kind, *args = node
    if kind == "literal":
        return args[0]
    if kind == "variable":
        return env[args[0]]
    if kind == "mark":
        tag, expr = args
        result = evaluate(expr, env, trace)
        trace[0] = (trace[0] * 31 + tag) % TRACE_MOD
        return result
    if kind == "call":
        a, b, c = [evaluate(expr, env, trace) for expr in args]
        return operation("%", a, 257) * 65536 + operation("%", b, 257) * 256 + operation("%", c, 257)
    code, a, b = args
    left = evaluate(a, env, trace)
    if code == "&&":
        return int(left != 0 and evaluate(b, env, trace) != 0)
    if code == "||":
        return int(left != 0 or evaluate(b, env, trace) != 0)
    return operation(code, left, evaluate(b, env, trace))


def make_tree(rng, depth, names=("x", "y", "z"), tag=1):
    if depth == 0 or rng.randrange(5) == 0:
        if rng.randrange(3):
            leaf = var(rng.choice(names))
        else:
            leaf = val(rng.choice((MIN, MIN+1, -4294967296, -65537, -257,
                                   -2, -1, 0, 1, 2, 127, 255, 65536,
                                   2147483647, 4294967296, MAX-1, MAX)))
        return mark(tag, leaf) if rng.randrange(3) == 0 else leaf
    if rng.randrange(12) == 0:
        return call(*(make_tree(rng, depth-1, names, tag*3+i) for i in range(3)))
    return op(rng.choice(OPS), make_tree(rng, depth-1, names, tag*2),
              make_tree(rng, depth-1, names, tag*2+1))


COMMON = """fn note(v,t) -> int scoped
    let stored=put(0,(get(0)*31+t)%1000000007)
    v
fn combine(a,b,c) -> int scoped
    (a%257)*65536+(b%257)*256+c%257
fn scope_inner(n) -> int scoped
    let vector=for k in 0..256
        n+k
    let sample=at(vector,0)+at(vector,255)
    let count=len(vector)
    let moved=move vector
    if n<0
        let temp=[n,0]
        sample+count+at(moved,1)+at(temp,0)
    else
        let temp=[n+1,0]
        sample+count+at(moved,2)+at(temp,0)
fn scope_origin(v: [int],n) -> [int] scoped v
    if n
        let fresh=[n,1]
        let sample=at(fresh,0)
        let moved=move fresh
        let value=at(moved,0)
        v
    else
        let fresh=[0,2]
        let sample=len(fresh)
        let moved=move fresh
        let value=at(moved,0)
        v
"""
PARAMS = "    let x=read(1)-128\n    let y=read(2)-128\n    let z=read(3)\n"
WIDE_PARAMS = "    let x=qword(1)\n    let y=qword(9)\n    let z=read(17)\n"
WIDE_READER = """fn qword(start)
    let first=read(start)
    for i in start+1..start+8 with v=first-256*(first>=128)
        v*256+read(i)
"""


def expr_case(label, expr, text=None):
    return (label, PARAMS + "    " + (text or render(expr)) + "\n",
            lambda env, trace: evaluate(expr, env, trace))


def branch_case(label, cond, first, after_first, second, after_second):
    body = PARAMS + f"    if {render(cond)}\n"
    body += f"        let t={render(first)}\n        {render(after_first)}\n"
    body += f"    else\n        let t={render(second)}\n        {render(after_second)}\n"

    def model(env, trace):
        cond_value = evaluate(cond, env, trace)
        env = dict(env)
        env["t"] = evaluate(first if cond_value else second, env, trace)
        return evaluate(after_first if cond_value else after_second, env, trace)
    return label, body, model


def fold_case(label, initial, step, final, length):
    body = PARAMS + f"    let t=for i in 0..{length} with s={render(initial)}\n"
    body += f"        {render(step)}\n    {render(final)}\n"

    def model(env, trace):
        env = dict(env)
        # length is always the input-derived z divided by 32.
        env["s"] = evaluate(initial, env, trace)
        for i in range(env["z"] // 32):
            env["i"] = i
            env["s"] = evaluate(step, env, trace)
        env["t"] = env["s"]
        return evaluate(final, env, trace)
    return label, body, model


def make_cases():
    x, y, z, t = map(var, ("x", "y", "z", "t"))
    cases = [
        expr_case("unguarded-min-div", op("/", val(MIN), val(-1))),
        expr_case("min-remainder", op("%", val(MIN), val(-1))),
        expr_case("dynamic-divisor", op("/", val(MIN), x)),
        expr_case("dynamic-remainder", op("%", val(MIN), x)),
        expr_case("sum-overflow", op("+", val(MAX), x)),
        expr_case("subtract-overflow", op("-", val(MIN), y)),
        expr_case("multiply-overflow", op("*", val(MAX), y)),
        expr_case("lazy-and-overflow", op("&&", mark(1, x), mark(2, op("+", val(MAX), val(1))))),
        expr_case("lazy-or-divide", op("||", mark(1, x), mark(2, op("/", val(1), val(0))))),
        expr_case("lazy-and-effects", op("&&", mark(1, x), mark(2, y))),
        expr_case("lazy-or-effects", op("||", mark(1, x), mark(2, y))),
        expr_case("argument-order", call(mark(1, x), mark(2, y), mark(3, z))),
        expr_case("nested-argument-order", call(mark(1, op("+", mark(2, x), mark(3, y))),
                     mark(4, op("&&", mark(5, x), mark(6, z))),
                     mark(7, op("/", mark(8, z), val(2))))),
        expr_case("precedence", op("||", op("&&", op("==", op("+", x, op("*", y, val(2))), z),
                     op(">", y, val(0))), op("<", x, val(0))),
                  "x + y * 2 == z && y > 0 || x < 0"),
        expr_case("left-association", op("-", op("+", op("-", x, y), z), y), "x - y + z - y"),
        expr_case("division-association", op("/", op("/", z, val(2)), val(3)), "z / 2 / 3"),
        expr_case("hex-boundary", op("+", val(MAX), x), "0x7FFFFFFFFFFFFFFF + x"),
        branch_case("branch-slot-proof", x, val(1), op("+", t, y), val(MAX), op("+", t, y)),
        branch_case("branch-trace", mark(1, x), mark(2, val(11)), op("+", t, mark(3, y)),
                    mark(4, val(12)), op("+", t, mark(5, z))),
        fold_case("fold-late-overflow", val(MAX-2), op("+", var("s"), val(1)), var("t"), "z/32"),
        fold_case("fold-skip-overflow", x, op("&&", var("s"), op("/", val(1), y)), var("t"), "z/32"),
        fold_case("fold-trace", x, op("+", var("s"), mark(2, op("+", var("i"), y))), var("t"), "z/32"),
    ]
    scope_body = PARAMS + """    let keep=[x,y,z]
    let sum=for j in 0..z with total=0
        total+scope_inner(x+y+j)
    let returned=scope_origin(keep,x)
    sum+at(returned,1)+at(keep,2)
"""

    def scope_model(env, trace):
        total = 0
        for j in range(env["z"]):
            v = env["x"] + env["y"] + j
            total += 4*v + (512 if v < 0 else 514)
        return total + env["y"] + env["z"]
    cases.append(("scoped-allocation-reuse", scope_body, scope_model))

    rng = random.Random(0x1A51C0DE)
    for i in range(36):
        cases.append(expr_case(f"tree-{i}", make_tree(rng, rng.randrange(2, 5))))
    for i in range(12):
        cases.append(branch_case(f"branch-{i}", make_tree(rng, 2), make_tree(rng, 2),
                                 make_tree(rng, 2, ("x", "y", "z", "t")), make_tree(rng, 2),
                                 make_tree(rng, 2, ("x", "y", "z", "t"))))
    for i in range(6):
        cases.append(fold_case(f"fold-{i}", make_tree(rng, 2),
                               make_tree(rng, 2, ("s", "i", "x", "y", "z")),
                               make_tree(rng, 1, ("x", "y", "t")), "z/32"))
    return cases


def make_wide_cases():
    x, y, z, t = map(var, ("x", "y", "z", "t"))
    cases = [expr_case(f"wide-{code}", op(code, x, y))
             for code in ("+", "-", "*", "/", "%", "<", ">=", "==")]
    cases.extend([
        expr_case("wide-lazy-quotient", op("&&", mark(1, y),
                                           op(">", op("/", mark(2, x), y), val(0)))),
        expr_case("wide-nested-remainder", op("+", op("%", mark(1, x), val(257)),
                                              op("%", mark(2, y), val(65536)))),
        expr_case("wide-call-effects", call(mark(1, x), mark(2, y), mark(3, z))),
        branch_case("wide-alternatives", op("<", x, y), val(17), op("*", t, y),
                    x, op("+", t, y)),
    ])
    rng = random.Random(0x519ED64)
    for i in range(6):
        cases.append(expr_case(f"wide-tree-{i}", make_tree(rng, 4)))
    # The input decoder produces general signed 64-bit operands rather than
    # byte-derived bounds, while the small tests retain direct read facts.
    return [(label, body.replace(PARAMS, WIDE_PARAMS, 1), model)
            for label, body, model in cases]


def program(cases, wide):
    result = COMMON + (WIDE_READER if wide else "")
    for i, (_, body, _) in enumerate(cases):
        result += f"fn property{i}(n)\n" + body
    result += "fn choose(i,n)\n"
    for i in range(len(cases) - 1):
        indent = "    " * (i + 1)
        result += f"{indent}if i=={i}\n{indent}    property{i}(n)\n{indent}else\n"
    result += "    " * len(cases) + f"property{len(cases)-1}(n)\n"
    result += """fn main(n)
    let sentinel=send(0,65)
    let answer=choose(read(0),n)
    let end=write_int(0,answer)
    write_lf(write_int(write_byte(end,32),get(0)))
"""
    return result.encode()


def invoke(command, data):
    env = dict(os.environ)
    env["NODE_NO_WARNINGS"] = "1"  # Suppress the host's WASI warning, not program diagnostics.
    return subprocess.run(command, input=data, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE, timeout=30, check=False, env=env)


def expected(case, inputs, wide):
    x, y, z = inputs
    trace = [0]
    try:
        value = case[2]({"x": x if wide else x-128, "y": y if wide else y-128, "z": z}, trace)
        return 0, f"{value} {trace[0]}\n".encode(), b""
    except Fault:
        return 2, b"", b""


def wire_input(index, inputs, wide):
    if not wide:
        return bytes([index, *inputs])
    x, y, z = inputs
    return bytes([index]) + x.to_bytes(8, "big", signed=True) + y.to_bytes(8, "big", signed=True) + bytes([z])


def in_process_wasi(compiler, suites, io):
    # Python is the sole case generator and oracle. Node provides the same
    # WASI Preview 1 execution host without per-case process startup.
    batches = []
    expected_totals = {"runs": 0, "faults": 0, "compilations": 0}
    b64 = lambda data: base64.b64encode(data).decode("ascii")
    for wide, cases, inputs in suites:
        for block in range(0, len(cases), 10):
            batch = cases[block:block+10]
            tests = []
            for i, case in enumerate(batch):
                for values in inputs:
                    exit_code, output, error = expected(case, values, wide)
                    if error:
                        raise AssertionError("unexpected diagnostic expectation")
                    tests.append({"label": f"{case[0]} {values}", "exit": exit_code,
                                  "output": b64(output), "input": b64(wire_input(i, values, wide))})
                    expected_totals["runs"] += 1
                    expected_totals["faults"] += exit_code == 2
            batches.append({"source": b64(io + b"\n" + program(batch, wide)), "tests": tests})
            expected_totals["compilations"] += 2
    helper = Path(__file__).with_name("differential-wasi.cjs")
    result = subprocess.run(["node", "--no-warnings", str(helper), str(compiler.resolve())],
                            input=json.dumps(batches).encode(), stdout=subprocess.PIPE,
                            stderr=subprocess.PIPE, timeout=120, check=False)
    if result.returncode != 0 or result.stderr or json.loads(result.stdout) != expected_totals:
        raise AssertionError(("WASI batch failure", result.returncode, result.stderr, result.stdout))
    return tuple(expected_totals[k] for k in ("runs", "faults", "compilations"))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("native", type=Path, help="verified native compiler")
    parser.add_argument("runner", nargs="?", type=Path, help="optional WASI runner")
    parser.add_argument("wasm", nargs="?", type=Path, help="verified WASI compiler")
    parser.add_argument("--in-process-wasi", action="store_true",
                        help="execute the WASI cases in one Node Preview 1 host")
    args = parser.parse_args()
    if args.in_process_wasi and not args.wasm:
        parser.error("--in-process-wasi requires the explicit WASI compiler")
    if bool(args.runner) != bool(args.wasm):
        parser.error("runner and wasm compiler are supplied together")
    targets = [("native", [str(args.native.resolve())], [])]
    if args.wasm and not args.in_process_wasi:
        runner = str(args.runner.resolve())
        targets.append(("WASI", [runner, str(args.wasm.resolve())], [runner]))
    suites = [(False, make_cases(), SMALL_INPUTS), (True, make_wide_cases(), WIDE_INPUTS)]
    root = Path(__file__).resolve().parents[2]
    io = (root / "stdlib/native/io.insi").read_bytes()
    total = faults = compilations = 0
    with tempfile.TemporaryDirectory(prefix="insi-differential-") as tmp:
        os.chmod(tmp, 0o700)
        for wide, cases, inputs_list in suites:
            for block in range(0, len(cases), 10):
                batch = cases[block:block+10]
                source = io + b"\n" + program(batch, wide)
                for name, compiler, runner in targets:
                    first = invoke(compiler, source)
                    second = invoke(compiler, source)
                    compilations += 2
                    if first.returncode or second.returncode or first.stderr or second.stderr:
                        raise AssertionError((name, block, first.stderr, second.stderr))
                    if not first.stdout or first.stdout != second.stdout:
                        raise AssertionError(("nondeterministic code", name, block))
                    # Distinct paths are needed by macOS native loader's signing cache.
                    binary = Path(tmp) / f"{name}-{int(wide)}-{block}"
                    binary.write_bytes(first.stdout)
                    binary.chmod(0o700)
                    for i, case in enumerate(batch):
                        for inputs in inputs_list:
                            want = expected(case, inputs, wide)
                            result = invoke(runner + [str(binary)], wire_input(i, inputs, wide))
                            actual = result.returncode, result.stdout, result.stderr
                            if actual != want:
                                raise AssertionError((name, case[0], inputs, want, actual, case[1]))
                            total += 1
                            faults += want[0] == 2
    names = [name for name, _, _ in targets]
    if args.in_process_wasi:
        more_runs, more_faults, more_compilations = in_process_wasi(args.wasm, suites, io)
        total += more_runs
        faults += more_faults
        compilations += more_compilations
        names.append("WASI")
    print(f"PASS: {sum(len(cases) for _, cases, _ in suites)} generated expression, branch, fold and scope cases; "
          f"{total} independent runtime comparisons ({faults} checked faults), "
          f"{compilations} deterministic compilation passes; "
          + " + ".join(names))


if __name__ == "__main__":
    main()
