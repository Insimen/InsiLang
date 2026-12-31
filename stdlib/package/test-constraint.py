#!/usr/bin/env python3
"""Independent constraint grammar and precedence oracle, synthetic only."""
import itertools
import operator
import random
import re
import subprocess
import sys

VERSION = re.compile(
    rb"(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)"
    rb"(?:-([A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*))?"
    rb"(?:\+([A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*))?"
)
OPS = {b"": operator.eq, b"=": operator.eq, b"<": operator.lt,
       b"<=": operator.le, b">": operator.gt, b">=": operator.ge}
COMMAND = sys.argv[1:]
assert COMMAND, "usage: test-constraint.py PROGRAM | WASI_RUNNER WASM_PROGRAM"

def version_key(raw):
    if not 5 <= len(raw) <= 128:
        return None
    match = VERSION.fullmatch(raw)
    if match is None:
        return None
    core = tuple(int(match[x]) for x in (1, 2, 3))
    if any(x > 2147483647 for x in core):
        return None
    pre = match[4]
    items = []
    if pre is not None:
        for value in pre.split(b"."):
            if value.isdigit():
                if len(value) > 1 and value.startswith(b"0"):
                    return None
                items.append((0, int(value)))
            else:
                items.append((1, value))
    return core, pre is None, tuple(items)

def parse_constraint(raw):
    if not 5 <= len(raw) <= 523:
        return None
    parts = raw.split(b" ")
    if not 1 <= len(parts) <= 4:
        return None
    result = []
    for part in parts:
        m = re.fullmatch(rb"(>=|<=|=|>|<)?(.*)", part, flags=re.DOTALL)
        key = version_key(m[2])
        if key is None:
            return None
        result.append((OPS[m[1] or b""], key))
    return result

def satisfies(candidate, constraint):
    key = version_key(candidate)
    terms = parse_constraint(constraint)
    assert key is not None and terms is not None
    return int(all(op(key, bound) for op, bound in terms))

def run(payload):
    return subprocess.run(COMMAND, input=payload, capture_output=True, timeout=20)

def check(payload, results):
    actual = run(payload)
    expected = b"".join(str(x).encode() + b"\n" for x in results)
    assert actual.returncode == 0, (actual.returncode, payload[:200], actual.stderr)
    assert actual.stdout == expected, (payload[:200], actual.stdout, expected)

versions = b"0.0.0 0.0.1 1.0.0-alpha 1.0.0-alpha.1 1.0.0-alpha.beta 1.0.0-beta 1.0.0-beta.2 1.0.0-beta.11 1.0.0-rc.1 1.0.0 1.0.0+001 1.0.0+abc 1.0.1 1.2.3 2.0.0 2147483647.0.0".split()
versions += [b"1.2.3-9" + b"9"*121, b"1.2.3-1" + b"0"*121,
             b"1.2.3+" + b"a"*122, b"2147483647.2147483647.2147483647"]
assert all(version_key(x) is not None for x in versions)
valid = [b"1.2.3", b"=1.2.3", b">=1.0.0 <2.0.0", b">1.2.3 <=1.2.3",
         b"<1.0.0", b"=1.0.0+one", b">=1.0.0-alpha <=1.0.0",
         b"1.0.0+one =1.0.0+two", b">=0.0.0 >=0.0.1 >=0.0.2 <9.0.0",
         b" ".join([b">=" + versions[-2]] * 4)]
assert len(valid[-1]) == 523
invalid = [
    b"", b"*", b"^1.2.3", b"~1.2.3", b"!=1.2.3", b"==1.2.3",
    b"=>1.2.3", b"=<1.2.3", b"><1.2.3", b">", b"<=", b"=", b"1.2",
    b"1.2.x", b">=1.2.3, <2.0.0", b">=1.2.3 || <2.0.0",
    b"1.2.3 - 2.0.0", b">= 1.2.3", b" >=1.2.3", b"1.2.3 ",
    b"1.2.3  <2.0.0", b"0.0.0 1.0.0 2.0.0 3.0.0 4.0.0",
    b">=01.0.0", b"=1.2.3-a.00", b">=2147483648.0.0",
    b">=1.2.3+" + b"a"*123, valid[-1] + b"a", b"1.0.0\xff",
    b">9.0.0 bad", b">9.0.0 <=1.0.0 garbage",
]
assert all(parse_constraint(x) is not None for x in valid)
assert all(parse_constraint(x) is None for x in invalid)
for v, op in itertools.product(versions, OPS):
    valid.append(op + v)

rng = random.Random(96289)
for _ in range(200):
    valid.append(b" ".join(rng.choice(tuple(OPS)) + rng.choice(versions)
                         for _ in range(rng.randrange(1, 5))))
assert all(parse_constraint(x) is not None for x in valid)
mutations = []
for _ in range(250):
    s = rng.choice(valid)
    i = rng.randrange(len(s) + 1)
    mutations.append(s[:i] + rng.choice([b"?", b"=", b".", b" ", b"+", b"0", b">"]) + s[i:])
rows = [(b"v\t" + x + b"\t\n", int(parse_constraint(x) is not None))
        for x in valid + invalid + mutations]
# All comparator forms against the canonical and boundary versions.
for x, v in itertools.product(valid[:10+6*len(versions)], versions):
    rows.append((b"c\t" + x + b"\t" + v + b"\n", satisfies(v, x)))
for _ in range(300):
    v, x = rng.choice(versions), rng.choice(valid)
    rows.append((b"c\t" + x + b"\t" + v + b"\n", satisfies(v, x)))
for i in range(0, len(rows), 24):
    cases = rows[i:i+24]
    check(b"".join(x[0] for x in cases), [x[1] for x in cases])
raw_cases = [b"1.2.3\t", b"1.2.3\n", b"1.2.3\r", b"1.2.3\x00", b"1.2.3\xff",
             b"", b"1.2.3", b"1.2.3\t<2.0.0", b"1.2.3\xc2\xa0<2.0.0"]
for raw in raw_cases:
    check(b"r" + raw, [int(parse_constraint(raw) is not None)])
# Nonmatching early clauses must not mask malformed later clauses.
rejected = [(b">9.0.0 bad", b"1.0.0"), (b"0.0.0 1.0.0 2.0.0 3.0.0 4.0.0", b"9.0.0"),
            (b"1.0.0", b"bad"), (b"1.0.0", b"01.0.0"), (b"", b"1.0.0"),
            (b">9.0.0 <=2.0.0 garbage", b"1.0.0"), (b">9.0.0  ", b"1.0.0")]
for x, v in rejected:
    result = run(b"c\t" + x + b"\t" + v + b"\n")
    assert result.returncode != 0 and not result.stdout, (x, v, result.returncode, result.stdout)
print(f"Version constraints: {len(rows)} oracle rows, {len(raw_cases)} raw cases, {len(rejected)} invalid calls passed.")
