#!/usr/bin/env python3
"""Independent exact rational rounding oracle for ordinary synthetic data."""
from fractions import Fraction
from math import ceil,floor,trunc
import random
import struct
import subprocess
import sys

MIN=-(1<<63)
MAX=(1<<63)-1
BOUND=1<<31

def expected(op,a,b,d,mode,out):
    if d<=0 or not 0<=mode<=4 or not 0<=out<=65535 or op==2 and b<=0:
        return -1,782,911,177,178
    if op==1 and (abs(a)>BOUND or abs(b)>BOUND) or op==2 and (abs(a)>BOUND or d>BOUND or b>BOUND):
        return -2,782,911,177,178
    f=Fraction(a if op==0 else a*b,d)
    if mode==0:
        result=trunc(f)
    elif mode==1:
        result=floor(f)
    elif mode==2:
        result=ceil(f)
    elif mode==3:
        magnitude=floor(abs(f)+Fraction(1,2))
        result=magnitude if f>=0 else -magnitude
    else:
        result=round(f)
    return 1,result if out==65535 else 782,result if out==65534 else 911,result if out==0 else 177,178

cases=[]
for a in (MIN,MIN+1,-MAX//2,-12,-7,-5,-3,-1,0,1,3,5,7,12,MAX//2,MAX-1,MAX):
    for d in (1,2,3,4,5,6,BOUND,MAX-1,MAX):
        for mode in range(5):
            cases.append((0,a,0,d,mode,65535))
for a in (-BOUND,-BOUND+1,-7,-1,0,1,7,BOUND-1,BOUND):
    for b in (-BOUND,-7,-1,0,1,7,BOUND):
        for d in (1,2,3,BOUND,MAX):
            for mode in range(5):
                cases.append((1,a,b,d,mode,65535))
for a in (-BOUND,-1,0,1,BOUND):
    for fr in (1,2,100,BOUND):
        for to in (1,2,100,BOUND):
            for mode in range(5):
                cases.append((2,a,to,fr,mode,65535))
for op in range(3):
    for d in (MIN,-1,0):
        cases.append((op,1,1,d,4,65535))
    for mode in (MIN,-1,5,MAX):
        cases.append((op,1,1,1,mode,65535))
    for out in (MIN,-1,65536,MAX):
        cases.append((op,1,1,1,4,out))
    for out in (0,65534,65535):
        cases.append((op,-3,1,2,4,out))
for a in (MIN,-BOUND-1,BOUND+1,MAX):
    cases.extend([(1,a,1,1,4,65535),(1,1,a,1,4,65535),(2,a,1,1,4,65535)])
for scale in (BOUND+1,MAX):
    cases.extend([(2,1,scale,1,4,65535),(2,1,1,scale,4,65535)])
for scale in (MIN,-1,0):
    cases.append((2,1,scale,1,4,65535))
rng=random.Random(91027)
for _ in range(600):
    op=rng.randrange(3)
    a=rng.randint(MIN,MAX) if op==0 else rng.randint(-BOUND,BOUND)
    b=rng.randint(-BOUND,BOUND) if op==1 else rng.randint(1,BOUND)
    d=rng.randint(1,BOUND if op==2 else MAX)
    cases.append((op,a,b,d,rng.randrange(5),65535))
# Small batches stay within the portable input/output limits.
for i in range(0,len(cases),96):
    batch=cases[i:i+96]
    data=b"".join(struct.pack("<Bqqqqq",*c) for c in batch)
    actual=subprocess.run(sys.argv[1:],input=data,capture_output=True,check=True).stdout
    expected_rows=[expected(*c) for c in batch]
    want=b"".join(("\t".join(map(str,r))+"\n").encode() for r in expected_rows)
    if actual!=want:
        for row,(got,desired) in enumerate(zip(actual.splitlines(),want.splitlines())):
            if got!=desired:
                raise AssertionError((batch[row],got,desired))
        raise AssertionError((len(actual),len(want)))
ok=sum(expected(*c)[0]==1 for c in cases)
print(f"PASS: {len(cases)} exact rational cases, {ok} admitted and {len(cases)-ok} refused, output/adjacent guard checked")
