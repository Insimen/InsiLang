#!/usr/bin/env python3
"""Independent exact sorted-order reference for synthetic signed readings."""
import itertools
import random
import struct
import subprocess
import sys
from fractions import Fraction
from math import floor,ceil

MIN=-(1<<63)
MAX=(1<<63)-1
cases=[]
for n in range(1,6):
    for values in itertools.product((MIN,0,MAX),repeat=n):
        for num,den in ((0,1),(1,4),(1,2),(3,4),(1,1)):
            for upper in (0,1):
                cases.append((values,0,0,n,num,den,upper,65535))
        for upper in (0,1):
            cases.append((values,1,0,n,0,0,upper,65535))
rng=random.Random(14572)
for _ in range(180):
    n=rng.randrange(1,257)
    values=[rng.choice((MIN,MAX,-1,0,1,rng.randint(MIN,MAX))) for _ in range(n)]
    start=rng.randrange(n)
    end=rng.randrange(start+1,n+1)
    den=rng.randrange(1,65537)
    cases.append((values,0,start,end,rng.randrange(den+1),den,rng.randrange(2),65535))
for values in ([MIN]*256,[MAX]*256,range(256),range(255,-1,-1),[MIN,MAX]*128,[-1,0]*128):
    for num in (0,1,16384,32768,65535,65536):
        for upper in (0,1):
            cases.append((values,0,0,256,num,65536,upper,65535))
for values in ((MIN,MIN+1),(MAX-1,MAX),(MIN,MAX),(-2,-1),(-1,0),(0,1),(-3,2)):
    for upper in (0,1):
        cases.append((values,1,0,2,0,0,upper,65535))
values=[MIN,7,7,-4,MAX]
for start,end,num,den,upper,dest in [
    (-1,5,1,2,0,65535),(3,2,1,2,0,65535),(0,6,1,2,0,65535),
    (5,5,0,1,0,65535),(0,5,-1,2,0,65535),(0,5,3,2,0,65535),
    (0,5,1,0,0,65535),(0,5,1,-1,0,65535),(0,5,1,65537,0,65535),
    (0,5,1,2,-1,65535),(0,5,1,2,2,65535),(0,5,1,2,0,-1),
    (0,5,1,2,0,65536),(MIN,5,1,2,0,65535),(0,MAX,1,2,0,65535),
    (0,5,MAX,2,0,65535),(0,5,1,MAX,0,65535),(0,5,1,2,0,MAX),
    (0,5,1,2,0,0),(0,5,1,2,1,65534),
]:
    cases.append((values,0,start,end,num,den,upper,dest))
cases.extend([(values,1,2,2,0,0,0,65535),(values,1,0,5,0,0,2,65535)])

def expected(values,kind,start,end,num,den,upper,dest):
    slots=[101,102,103,-456]
    if kind==1:
        num,den=1,2
    if not 0<=start<end<=len(values) or not 1<=den<=65536 or not 0<=num<=den or upper not in (0,1) or not 0<=dest<=65535:
        return [-1,*slots]
    rank=Fraction((end-start-1)*num,den)
    index=ceil(rank) if upper else floor(rank)
    result=sorted(values[start:end])[index]
    if dest in (0,1,65534,65535):
        slots[(0,1,65534,65535).index(dest)]=result
    return [1,*slots]

def record(values,kind,start,end,num,den,upper,dest):
    header=struct.pack("<HBqqqqqq",len(values),kind,start,end,num,den,upper,dest)+bytes(7)
    return header+struct.pack("<256q",*values,*([0]*(256-len(values))))

for i in range(0,len(cases),24):
    batch=cases[i:i+24]
    data=b"".join(record(*c) for c in batch)
    got=subprocess.run(sys.argv[1:],input=data,capture_output=True,check=True).stdout
    rows=[expected(*c) for c in batch]
    want=b"".join(("\t".join(map(str,row))+"\n").encode() for row in rows)
    if got != want:
        for n,(actual,desired) in enumerate(zip(got.splitlines(),want.splitlines())):
            if actual!=desired:
                raise AssertionError((batch[n],actual,desired))
        raise AssertionError((len(got),len(want)))
accepted=sum(expected(*c)[0]==1 for c in cases)
print(f"PASS: {len(cases)} exact rank cases ({accepted} admitted, {len(cases)-accepted} refused), output and scratch boundary guards checked")
