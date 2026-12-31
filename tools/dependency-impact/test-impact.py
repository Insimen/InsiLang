#!/usr/bin/env python3
"""Independent synthetic DAG closure and canonical-order oracle."""
import random
import subprocess
import sys

runner = sys.argv[1] if len(sys.argv) == 5 else None
program, planner, api = sys.argv[-3:]
def invoke(tool, data):
    return subprocess.run(([runner] if runner else []) + [tool], input=data,
                          capture_output=True, timeout=20)

def order_of(deps):
    pending = set(range(len(deps)))
    result = []
    while pending:
        ready = [i for i in pending if not (deps[i] & pending)
                 and (i != len(deps)-1 or len(pending) == 1)]
        assert ready, "oracle requires DAG"
        chosen = min(ready)
        pending.remove(chosen)
        result.append(chosen)
    return result

def closure(deps, changed):
    result = set(changed)
    while True:
        added = {i for i, d in enumerate(deps) if d & result} - result
        if not added:
            return result
        result.update(added)

def records(names, deps, order=None):
    if order is None:
        order = order_of(deps)
    return (str(len(names)).encode() + b"\n" +
            b"".join(str(i).encode() + b"\n" for i in order) +
            b"".join(name + b" " + str(sum(1 << d for d in dep)).encode() + b"\n"
                     for name, dep in zip(names, deps)))

def payload(names, changed, data):
    return str(len(changed)).encode() + b"\n" + b"".join(names[i]+b"\n" for i in changed) + data

def expected(names, deps, changed):
    affected = closure(deps, changed)
    return b"".join(names[i]+b"\n" for i in order_of(deps) if i in affected)

cases = 0
def check(names, deps, changed, graph=None):
    global cases
    graph = records(names, deps) if graph is None else graph
    data = payload(names, changed, graph)
    result = invoke(program, data)
    want = expected(names, deps, changed)
    assert result.returncode == 0 and result.stdout == want, (data, result.returncode, result.stdout, want, result.stderr)
    cases += 1

# Exact existing graph planner, not an invented planner output.
names = [b"b", b"a", b"app"]
deps = [{1}, set(), {0}]
source = b"module b\nuse a\nmodule a\nmodule app\nuse b\n"
actual = invoke(planner, source)
assert actual.returncode == 0 and actual.stdout == records(names,deps)
for changed in [[], [0], [1], [2], [2,1], [0,1,2]]:
    check(names, deps, changed, actual.stdout)

# Seeded DAGs with varied sizes, nontrivial topological permutations,
# and varied changed subsets.
rng = random.Random(742251)
for _ in range(60):
    n = rng.randrange(1, 17)
    perm = list(range(n-1))
    rng.shuffle(perm)
    perm.append(n-1)
    deps = [set() for i in range(n)]
    for i, module in enumerate(perm):
        deps[module] = {d for d in perm[:i] if rng.randrange(4) == 0}
    names = [f"m{i:02d}".encode() for i in range(n-1)] + [b"app"]
    for changed in [[], [rng.randrange(n)], rng.sample(range(n),rng.randrange(n+1))]:
        check(names, deps, changed)

# All 16 modules, long admitted names, reverse chain and disconnected app.
names = [(b"M" + str(i).encode()).ljust(48,b"x") for i in range(15)] + [b"app"]
for deps in [[{i+1} for i in range(14)] + [set(), {0}],
             [set() for _ in range(16)],
             [set()] + [set(range(i)) for i in range(1,16)]]:
    for changed in [[], [0], [14], [15], list(range(16))]:
        check(names,deps,changed)

names = [b"a",b"b",b"app"]
graph = records(names,[set(),set(),{0,1}])
valid = payload(names,[0],graph)
invalid = [
    b"", valid[:-1], valid+b"extra\n", b"0\n0\n", b"0\n17\n",
    b"17\n"+graph, b"01\na\n"+graph, b"1\nmissing\n"+graph,
    b"2\na\na\n"+graph, b"1\n\n"+graph, b"1\n"+b"x"*49+b"\n"+graph,
    b"1\n1bad\n"+graph, b"1\na\r\n"+graph, b"1\na\x00\n"+graph,
    valid.replace(b"3\n0\n1\n2\n",b"3\n1\n0\n2\n"), # safe DAG, noncanonical order
    valid.replace(b"3\n0\n1\n2\n",b"3\n0\n0\n2\n"), # duplicate
    valid.replace(b"3\n0\n1\n2\n",b"3\n0\n2\n1\n"), # app not last
    valid.replace(b"3\n0\n1\n2\n",b"3\n0\n1\n3\n"), # missing index
    valid.replace(b"a 0\n",b"a 1\n"), # self
    valid.replace(b"a 0\n",b"a 4\n"), # app dependency
    valid.replace(b"a 0\n",b"a 8\n"), # out of range
    valid.replace(b"a 0\n",b"a 65536\n"),
    valid.replace(b"a 0\n",b"a 00\n"),
    valid.replace(b"a 0\n",b"a -1\n"),
    valid.replace(b"a 0\n",b"a  0\n"),
    valid.replace(b"a 0\n",b"a 2\n").replace(b"b 0\n",b"b 1\n"), # cycle
    valid.replace(b"b 0\n",b"a 0\n"), # duplicate module
    valid.replace(b"app 3\n",b"other 3\n"),
    valid.replace(b"a 0\n",b"app 0\n"),
    valid.replace(b"app 3\n",b"app 3\r\n"),
    b"0\n"+b"x"*2047,
]
assert len(set(invalid)) == len(invalid)
for data in invalid:
    outcome = invoke(program,data)
    assert outcome.returncode != 0 and not outcome.stdout, (data,outcome.returncode,outcome.stdout,outcome.stderr)
print(f"Dependency impact: {cases} exact DAG/changed-set cases, {len(invalid)} invalid records refused.")

actual = invoke(api,b"0")
assert actual.returncode == 0 and actual.stdout == b"7\n", (actual.returncode, actual.stdout, actual.stderr)
for mode in b"1234567":
    actual = invoke(api,bytes([mode]))
    assert actual.returncode != 0 and not actual.stdout, (mode,actual.returncode,actual.stdout,actual.stderr)
print("Dependency impact API: 7 direct assertions and 7 invalid argument cases passed.")
