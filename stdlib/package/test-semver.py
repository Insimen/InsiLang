#!/usr/bin/env python3
"""Independent grammar/precedence oracle for native and WASI versions."""
import itertools
import random
import re
import subprocess
import sys

pattern = re.compile(
    rb"(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)"
    rb"(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?"
    rb"(?:\+([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?"
)
argv = sys.argv[1:]
if not argv:
    raise SystemExit("usage: test-semver.py PROGRAM | WASI_RUNNER WASM_PROGRAM")

def model(s):
    m = pattern.fullmatch(s)
    if not m or len(s) > 128:
        return None
    parts = tuple(map(int, m.group(1, 2, 3)))
    if max(parts) > 2147483647:
        return None
    identifiers = m[4].split(b".") if m[4] is not None else None
    if identifiers is not None:
        if any(x.isdigit() and len(x) > 1 and x.startswith(b"0") for x in identifiers):
            return None
        keys = tuple((0, int(x)) if x.isdigit() else (1, x) for x in identifiers)
    else:
        keys = ()
    return parts, identifiers is None, keys

def compare(a, b):
    x, y = model(a), model(b)
    assert x is not None and y is not None
    return (x > y) - (x < y)

def run(data):
    return subprocess.run(argv, input=data, capture_output=True, timeout=20)

def check(data, expected):
    p = run(data)
    assert p.returncode == 0, (p.returncode, data[:200], p.stderr)
    expected_bytes = b"".join(str(x).encode() + b"\n" for x in expected)
    assert p.stdout == expected_bytes, (data[:200], p.stdout, expected_bytes)

canonical = b"1.0.0-alpha 1.0.0-alpha.1 1.0.0-alpha.beta 1.0.0-beta 1.0.0-beta.2 1.0.0-beta.11 1.0.0-rc.1 1.0.0".split()
for i, j in itertools.product(range(len(canonical)), repeat=2):
    assert compare(canonical[i], canonical[j]) == (i > j) - (i < j)
valid = canonical + [
    b"0.0.0", b"2147483647.2147483647.2147483647", b"1.2.3+001",
    b"1.2.3-01a", b"1.2.3--", b"1.2.3-0", b"1.2.3-Z",
    b"1.2.3-a", b"1.2.3-9", b"1.2.3-10", b"1.2.3-9" + b"9"*121,
    b"1.2.3-1" + b"0"*121, b"1.2.3+" + b"a"*122, b"1.2.3-a" + b".a"*60,
    b"1.2.3-rc.1+build.000", b"1.2.3-rc.1+foo", b"1.2.3-rc.1",
]
invalid = [
    b"", b"1", b"1.0", b"v1.2.3", b"01.2.3", b"1.02.3", b"1.2.03",
    b"1.2.3.4", b"1..3", b".1.2", b"1.2.", b"1.2.a", b"-1.2.3",
    b"2147483648.0.0", b"0.2147483648.0", b"0.0.2147483648",
    b"99999999999999999999999.0.0", b"1.2.3-", b"1.2.3+", b"1.2.3-01",
    b"1.2.3-a.00", b"1.2.3-a..b", b"1.2.3-.a", b"1.2.3-a.",
    b"1.2.3-+b", b"1.2.3+.", b"1.2.3+b.", b"1.2.3+a+b",
    b"1.2.3+aa..bb", b"1.2.3-a_b", b"1.2.3-a/b", b"1.2.3-!",
    b"1.2.3 ", b" 1.2.3", b"1.2.3-a\x00", b"1.2.3-\xc3\xa9",
    b"1.2.3+" + b"a"*123, b"1.2.3-0" + b"0"*121,
]
assert all(model(x) is not None for x in valid)
assert all(model(x) is None for x in invalid)
rng = random.Random(7689)
alphabet = b"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-"
def random_version():
    core = b".".join(str(rng.choice([0, 1, 2, 10, 2147483647, rng.randrange(2147483648)])).encode() for _ in range(3))
    if rng.randrange(2):
        pieces = [str(rng.randrange(10**20)).encode() if rng.randrange(2)
                  else b"x" + bytes(rng.choice(alphabet) for _ in range(rng.randrange(6)))
                  for _ in range(rng.randrange(1, 4))]
        core += b"-" + b".".join(pieces)
    if rng.randrange(2):
        core += b"+b.01"
    return core
valid.extend(random_version() for _ in range(120))
valid.extend(b"1.2.3-" + str(i).encode() for i in range(30))
mutations = []
for _ in range(200):
    parent = rng.choice(valid)
    pos = rng.randrange(len(parent) + 1)
    mutations.append(parent[:pos] + rng.choice([b"?", b".", b"0", b"+", b"-", b"_", b" "]) + parent[pos:])
rows = [(b"v\t" + s + b"\t\n", int(model(s) is not None)) for s in valid + invalid + mutations]
for s in valid:
    for part in range(3):
        rows.append((str(part).encode() + b"\t" + s + b"\t\n", model(s)[0][part]))
pairs = list(itertools.product(canonical, repeat=2))
pairs.extend(itertools.product(valid[8:24], repeat=2))
pairs.extend((rng.choice(valid), rng.choice(valid)) for _ in range(400))
pairs.extend((a, a) for a in valid)
for a, b in pairs:
    rows.append((b"c\t" + a + b"\t" + b + b"\n", compare(a, b)))
for offset in range(0, len(rows), 32):
    batch = rows[offset:offset+32]
    check(b"".join(r[0] for r in batch), [r[1] for r in batch])
for raw in [b"1.2.3\t", b"1.2.3\n", b"1.2.3\r", b"1.2.3\x7f", b"1.2.3\xff", b"1.2.3\x00", b"1.2.3", b""]:
    check(b"r" + raw, [int(model(raw) is not None)])
for rejected in [b"c\t1.2.3\tbad\n", b"c\tbad\t1.2.3\n", b"0\tbad\t\n", b"3\t1.2.3\t\n", b"/\t1.2.3\t\n"]:
    p = run(rejected)
    assert p.returncode != 0 and not p.stdout, (rejected, p.returncode, p.stdout)
print(f"Semantic versions: {len(rows)} oracle rows, 8 raw cases, 5 invalid calls passed.")
