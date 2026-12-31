#!/usr/bin/env python3
"""Independent exact-integer oracle for local streaming analytics."""
import random
import struct
import subprocess
import sys
from fractions import Fraction

def state(values):
    return [len(values), sum(values), sum(x*x for x in values),
            min(values, default=0), max(values, default=0)]

def expected(commands):
    a, b, fraction = [], [], [123, -456]
    result = []
    for op, arg in commands:
        status = 1
        if op in (1, 2):
            target = a if op == 1 else b
            if not -32768 <= arg <= 32767:
                status = -2
            elif len(target) == 65536:
                status = -3
            else:
                target.append(arg)
        elif op == 3:
            if len(a)+len(b)>65536:
                status = -3
            else:
                a.extend(b)
        elif op == 4:
            if arg not in (0, 1):
                status = -1
            elif len(a)<=arg:
                status = -4
            else:
                n,s,q,*_ = state(a)
                fraction = [n*q-s*s,n*(n-arg)]
                mean = Fraction(s,n)
                independent = sum((x-mean)**2 for x in a)/(n-arg)
                assert Fraction(*fraction)==independent
        elif op in (5,6):
            target = a if op == 5 else b
            value = -32768 if op == 5 else 32767
            if len(target)+arg>65536:
                target.extend([value]*(65536-len(target)))
                status=-3
            else:
                target.extend([value]*arg)
        elif op in (7,8,9,10):
            status=-1   # tests intentionally choose invalid reservations/modes
        else:
            raise AssertionError(op)
        result.append([status,*state(a),*state(b),*fraction,606])
    return result

def check(commands):
    payload = b"".join(struct.pack("<Bq",*command) for command in commands)
    oracle=expected(commands)
    actual=subprocess.run(sys.argv[1:],input=payload,capture_output=True,check=True).stdout
    want=b"".join(("\t".join(map(str,row))+"\n").encode() for row in oracle)
    if actual!=want:
        for n,(got,expected_line) in enumerate(zip(actual.splitlines(),want.splitlines())):
            if got!=expected_line:
                raise AssertionError((n,commands[n],got,expected_line))
        raise AssertionError((len(actual),len(want)))
    return len(commands)

rng=random.Random(32138)
cases=[
    [(4,0),(4,1),(4,2),(3,0),(1,-32769),(1,32768),(1,-2**63),(1,2**63-1),
     (7,10),(7,11),(7,8),(7,-1),(7,65532),(8,10),(8,9),(8,14),(8,-1),
     (8,65535),(9,-1),(9,65532),(10,-1),(10,65532),(1,0),(4,0),(4,1)],
    [(1,-32768),(2,32767),(3,0),(4,0),(4,1),(1,32767),(4,0),(4,1),(3,0),(4,0),(4,1)],
    [(5,65536),(4,0),(4,1),(1,1),(2,3),(3,0),(4,0)],
    [(5,32768),(6,32768),(3,0),(4,0),(4,1),(3,0),(4,1),(1,-32768)],
    [(6,65536),(3,0),(4,0),(4,1),(3,0)],
]
# Check partitioned versus one-by-one results through the same exact oracle.
for _ in range(24):
    data=[rng.randrange(-32768,32768) for _ in range(rng.randrange(2,85))]
    split=rng.randrange(len(data)+1)
    cases.append([(1,x) for x in data]+[(4,0),(4,1)])
    cases.append([(1,x) for x in data[:split]]+[(2,x) for x in data[split:]]+[(3,0),(4,0),(4,1)])
count=sum(check(c) for c in cases)
print(f"PASS: {len(cases)} streams, {count} exact operation states, variance fractions, source/guard preservation")
