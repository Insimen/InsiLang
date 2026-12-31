#!/usr/bin/env python3
"""Independent finite-list precedence/constraint oracle; synthetic versions only."""
import operator
import random
import re
import subprocess
import sys

GRAMMAR = re.compile(rb"(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?(?:\+([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?")
OPS = {b"": operator.eq, b"=": operator.eq, b"<": operator.lt,
       b"<=": operator.le, b">": operator.gt, b">=": operator.ge}
command = sys.argv[1:]
assert command, "usage: test-select.py PROGRAM | WASI_RUNNER WASM_PROGRAM"

def key(raw):
    match = GRAMMAR.fullmatch(raw)
    if not match or not 5 <= len(raw) <= 128:
        return None
    core = tuple(map(int, match.group(1, 2, 3)))
    if max(core) > 2147483647:
        return None
    prerelease = match[4]
    ids = []
    if prerelease is not None:
        for token in prerelease.split(b"."):
            if token.isdigit():
                if len(token) > 1 and token.startswith(b"0"):
                    return None
                ids.append((0, int(token)))
            else:
                ids.append((1, token))
    return core, prerelease is None, tuple(ids)

def parse_constraint(raw):
    terms = raw.split(b" ")
    if not 5 <= len(raw) <= 523 or not 1 <= len(terms) <= 4:
        return None
    parsed = []
    for term in terms:
        m = re.fullmatch(rb"(>=|<=|=|>|<)?(.*)", term, re.DOTALL)
        version = key(m[2])
        if version is None:
            return None
        parsed.append((OPS[m[1] or b""], version))
    return parsed

def expected(raw, candidates):
    tests = parse_constraint(raw)
    assert tests is not None and len(candidates) <= 32
    suitable = []
    start = 0
    for version in candidates:
        ranking = key(version)
        assert ranking is not None
        if all(op(ranking, bound) for op, bound in tests):
            suitable.append((ranking, start, version))
        start += len(version) + 1
    assert start <= 4128
    if not suitable:
        return b"-1\n\n"
    _, index, version = max(suitable, key=lambda item: item[0])
    return str(index).encode() + b"\n" + version + b"\n"

def run(data):
    return subprocess.run(command, input=data, capture_output=True, timeout=25)

cases = 0
def check(constraint, candidates):
    global cases
    data = constraint+b"\n"+b"".join(x+b"\n" for x in candidates)
    actual = run(data)
    want = expected(constraint,candidates)
    assert actual.returncode == 0 and actual.stdout == want, (data, actual.returncode, actual.stdout, want, actual.stderr)
    cases += 1

canonical = b"1.0.0-alpha 1.0.0-alpha.1 1.0.0-alpha.beta 1.0.0-beta 1.0.0-beta.2 1.0.0-beta.11 1.0.0-rc.1 1.0.0".split()
check(b">=1.0.0-alpha",canonical)
check(b"<1.0.0",canonical)
check(b"<1.0.0",list(reversed(canonical)))
check(b"1.0.0",[b"1.0.0+first",b"1.0.0+second",b"1.0.0"])
check(b"1.0.0+match",[b"1.0.0+other",b"1.0.0+match"])
check(b"1.0.0",[b"0.0.1",b"1.0.0+exact",b"1.0.0+exact"])
check(b">1.0.0 <=1.0.0",canonical)
check(b">=0.0.0",[])
check(b">=0.0.0",[b"0.0.0"])
check(b">=0.0.0",[b"2147483647.2147483647.2147483647",b"1.0.0"])
long = b"1.2.3+" + b"a"*122
check(b">=1.0.0",[long]*32)
check(b">=1.0.0",[long]*31+[b"2.2.3+"+b"b"*122])
check(b">=0.0.0",[b"1.2.3-9"+b"9"*121,b"1.2.3-1"+b"0"*121])
check(b">=0.0.0",[b"1.0.0"]*31+[b"2.0.0"])
check(b" ".join([b">="+long]*4),[long,b"2.0.0"])

rng = random.Random(78932)
versions = canonical+[b"0.0.0",b"1.2.3",b"1.2.3+01",b"1.2.3-Z",b"1.2.3-z",b"2.0.0",b"2147483647.0.0",long]
for _ in range(100):
    base = b".".join(str(rng.choice((0,1,2,10,rng.randrange(2147483648)))).encode() for _ in range(3))
    if rng.randrange(3) == 1:
        base += b"-" + str(rng.randrange(10**30)).encode()
    elif rng.randrange(3) == 1:
        base += b"-Beta.1"
    if rng.randrange(2):
        base += b"+b." + str(rng.randrange(100)).encode()
    versions.append(base)
assert all(key(x) is not None for x in versions)
for _ in range(130):
    candidates = [rng.choice(versions) for _ in range(rng.randrange(33))]
    constraint = b" ".join(rng.choice(tuple(OPS))+rng.choice(versions) for _ in range(rng.randrange(1,5)))
    check(constraint,candidates)
for i in range(14):
    selected = versions[i]
    candidates = [rng.choice(versions) for _ in range(8)]+[selected]
    if b"+" not in selected and len(selected)<=123:
        candidates.append(selected+b"+test")
    check(b"="+selected,candidates)
bad = [
    b"", b"bad", b"bad\n", b"\n", b"bad\n1.0.0\n",
    b">=1.0.0\n1.0.0", b">=1.0.0\n1.0.0\n\n",
    b">=0.0.0\n2147483647.2147483647.2147483647\nbad\n",
    b">9.0.0\n1.0.0\n01.0.0\n", b">=1.0.0\n1.0.0-a.01\n",
    b">=1.0.0\n1.0.0+\n", b">=1.0.0\n1.0.0\r\n",
    b">=1.0.0\n1.0.0\x00\n", b">=1.0.0\n1.0.0\xff\n",
    b">=1.0.0\n1.0.0\t\n", b">=1.0.0\n1.0.0 \n",
    b">=0.0.0\n"+b"1.0.0\n"*33,
    b">=0.0.0\n"+(long+b"\n")*32+b"1",
    b">=0.0.0\n"+long+b"a\n", b">=0.0.0\n"+b"x"*4129+b"\n",
    b">=1.0.0  <2.0.0\n1.2.3\n", b"^1.0.0\n1.2.3\n",
    b">=1.0.0\n1.0.0\n2147483648.0.0\n",
    b">=1.0.0\n1.0.0\n1.0.0",
]
for payload in bad:
    result = run(payload)
    assert result.returncode != 0 and not result.stdout, (payload[:200],result.returncode,result.stdout,result.stderr)
print(f"Version selection: {cases} exact finite-list cases, {len(bad)} invalid inputs refused.")
