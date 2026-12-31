#!/usr/bin/env python3
"""Independent memory/arena property oracle for portable InsiLang.

The compiler and programs under test are InsiLang; Python is a QA harness
that computes expected results with immutable tuples/bytes, not pointers.
No benchmark workloads or third-party language/compiler comparisons.
"""
import argparse
import base64
import json
import os
from pathlib import Path
import random
import subprocess
import tempfile


def run(command, stdin):
    return subprocess.run(command, input=stdin, capture_output=True,
                          check=False, timeout=45,
                          env={**os.environ, "NODE_NO_WARNINGS": "1"})


def lines(*values):
    return "".join(f"{n}\n" for n in values).encode("ascii")


# Each recursive stack frame has a separate live vector. Compute its
# complete contents in a separate mathematical model, ignoring allocation.
def recurse(depth, size, seed, step):
    v = tuple(seed + k * step for k in range(size))
    result = v[0] + v[-1]
    if depth:
        result += recurse(depth - 1, size, seed + 13, step - 1)
        result += v[(depth + size - 1) % size]
    return result


def churn(size, seed, step, depth):
    return sum(recurse(depth, size, seed + i, step) for i in range(600))


def split_byte(value):
    assert 0 <= value <= 510
    return min(value, 255), max(value - 255, 0)


def cases():
    rng = random.Random(0x1A511A)
    checks = []
    def add(label, wire, result):
        checks.append((label, bytes(wire), 0 if result is not None else 2,
                       result if result is not None else b""))
    sizes = [1, 2, 3, 7, 31, 63, 64, 65, 127, 128, 129, 255, 256]
    # Every size crosses both terminal owned-return alternatives and varies
    # sign and recursion depth. Every live caller vector is emitted exactly.
    for i, size in enumerate(sizes):
        for branch in (0, 1):
            seed = rng.choice([-128, -1, 0, 1, 127])
            step = rng.choice([-128, -19, -1, 0, 1, 73, 127])
            depth = (i + branch) % 5
            vector = tuple(seed + j * step for j in range(size))
            add(f"vector-{size}-depth{depth}-branch{branch}", [0, size - 1,
                seed + 128, step + 128, depth, branch],
                lines(churn(size, seed, step, depth), size, vector[-1], *vector))
    for i in range(16):
        size = rng.randrange(1, 257)
        seed = rng.randrange(-128, 128)
        step = rng.randrange(-128, 128)
        depth = rng.randrange(5)
        branch = rng.randrange(2)
        vector = tuple(seed + j * step for j in range(size))
        add(f"vector-random-{i}", [0,size-1,seed+128,step+128,depth,branch],
            lines(churn(size,seed,step,depth),size,vector[-1],*vector))
    # Bounds: valid first/last, invalid -1 and size, also zero-length and
    # oversized (257) allocations. Seed/stride are signed.
    for size in (0, 1, 2, 63, 64, 65, 255, 256, 257):
        for index in sorted({-1, 0, max(0, size-1), size}):
            low, high = split_byte(size)
            ilow, ihigh = split_byte(index+1)
            value = lines(-5 + index * 13) if size<=256 and 0<=index<size else None
            add(f"index-size{size}-at{index}", [2, low, 123, 141, ilow, high, ihigh], value)
    # Byte views include empty, full, middle, end cursor, and out-of-range
    # slices over binary payloads. The view survives heavy integer churn.
    for size in (0, 1, 2, 17, 63, 64, 127, 255, 256, 32767, 32768, 65529, 65530):
        payload = bytes(rng.randrange(256) for _ in range(size))
        for left,count in sorted({(0,0),(0,size),
                     (size,0),(max(0,size//2),size//2),
                     (size,1),(size+1,0)}):
            seed = rng.randrange(-128,128)
            valid = left <= size and count <= size-left
            add(f"bytes-size{size}-slice{left}+{count}",
                bytes([1])+left.to_bytes(2,"little")+count.to_bytes(2,"little")+bytes([seed+128])+payload,
                lines(churn(256,seed,-7,3))+payload[left:left+count] if valid else None)
    return checks


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("native", type=Path)
    p.add_argument("wasm", type=Path, nargs="?",
                   help="optional verified WASI compiler; Node executes Preview1")
    a = p.parse_args()
    here = Path(__file__).resolve().parent
    root = here.parents[1]
    source = (root/"stdlib/native/io.insi").read_bytes() + b"\n" + (here/"memory-differential.insi").read_bytes()
    tests = cases()
    faults = sum(status == 2 for _,_,status,_ in tests)
    with tempfile.TemporaryDirectory(prefix="insi-memory-differential-") as temporary:
        compiler = [str(a.native.resolve())]
        first, second = run(compiler, source), run(compiler, source)
        assert first.returncode == second.returncode == 0, (first.stderr,second.stderr)
        assert not first.stderr and not second.stderr and first.stdout and first.stdout == second.stdout
        binary = Path(temporary)/"native"
        binary.write_bytes(first.stdout)
        binary.chmod(0o700)
        for name, wire, status, output in tests:
            result = run([str(binary)],wire)
            assert (result.returncode,result.stdout,result.stderr)==(status,output,b""), (
                name,wire.hex(),status,result.returncode,output[:120],result.stdout[:120],result.stderr)
    targets=1
    if a.wasm:
        encode=lambda b:base64.b64encode(b).decode("ascii")
        batch=[{"source":encode(source),"tests":[{"label":name,"input":encode(wire),
                 "exit":status,"output":encode(output)} for name,wire,status,output in tests]}]
        result=run(["node","--no-warnings",str(here/"differential-wasi.cjs"),str(a.wasm.resolve())],
                   json.dumps(batch).encode("ascii"))
        assert result.returncode==0 and not result.stderr, (result.returncode,result.stderr)
        assert json.loads(result.stdout)=={"runs":len(tests),"faults":faults,"compilations":2}
        targets+=1
    print(f"PASS: {len(tests)} memory cases across {targets} targets, "
          f"{len(tests)*targets} exact comparisons, {faults*targets} boundary refusals, "
          f"{targets*2} deterministic compilation passes")


if __name__=="__main__":
    main()
