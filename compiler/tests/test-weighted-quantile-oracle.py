#!/usr/bin/env python3
"""Independent sorted cumulative-weight reference, exact rational ranks."""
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
for n in range(1,4):
    for pairs in itertools.product(tuple(itertools.product((MIN,0,MAX),(0,1,2))),repeat=n):
        values,weights=zip(*pairs)
        for num,den in ((0,1),(1,4),(1,2),(3,4),(1,1)):
            for upper in (0,1):
                cases.append((values,weights,0,0,n,num,den,upper,65535))
        for upper in (0,1):
            cases.append((values,weights,1,0,n,0,0,upper,65535))
rng=random.Random(72213)
for _ in range(180):
    n=rng.randrange(1,257)
    values=[rng.choice((MIN,MAX,-1,0,1,rng.randint(MIN,MAX))) for _ in range(n)]
    weights=[rng.choice((0,1,2,65535,rng.randrange(65536))) for _ in range(n)]
    start=rng.randrange(n)
    end=rng.randrange(start+1,n+1)
    den=rng.randrange(1,65537)
    cases.append((values,weights,0,start,end,rng.randrange(den+1),den,rng.randrange(2),65535))
for values,weights in [([MIN]*256,[65535]*256),([MAX]*256,[65535]*256),
                       (range(256),[65535]*256),(range(255,-1,-1),[65535]*256),
                       ([MIN,MAX]*128,[65535]*256),([MIN,MAX]*128,[0,65535]*128),
                       ([-2,-1,0,1]*64,[1,65535,0,2]*64),([0]*256,[0]*256)]:
    for num in (0,1,16384,32768,65535,65536):
        for upper in (0,1):
            cases.append((values,weights,0,0,256,num,65536,upper,65535))
values=[MIN,7,7,-4,MAX]
weights=[0,1,2,0,3]
for start,end,num,den,upper,dest in [
    (-1,5,1,2,0,65535),(3,2,1,2,0,65535),(0,6,1,2,0,65535),
    (5,5,0,1,0,65535),(0,5,-1,2,0,65535),(0,5,3,2,0,65535),
    (0,5,1,0,0,65535),(0,5,1,-1,0,65535),(0,5,1,65537,0,65535),
    (0,5,1,2,-1,65535),(0,5,1,2,2,65535),(0,5,1,2,0,-1),
    (0,5,1,2,0,65536),(MIN,5,1,2,0,65535),(0,MAX,1,2,0,65535),
    (0,5,MAX,2,0,65535),(0,5,1,MAX,0,65535),(0,5,1,2,0,MAX),
    (0,5,1,2,0,0),(0,5,1,2,1,65534),
]:
    cases.append((values,weights,0,start,end,num,den,upper,dest))
for invalid in (MIN,-1,65536,MAX):
    for pos in range(5):
        changed=weights[:];changed[pos]=invalid
        cases.append((values,changed,0,0,5,1,2,0,65535))
        if pos==0:
            cases.append((values,changed,0,1,5,1,2,1,65535))
        elif pos==4:
            cases.append((values,changed,0,0,4,1,2,1,65535))
cases.extend([(values,[1],0,0,5,1,2,0,65535),(values,weights+[1],0,0,5,1,2,0,65535),
              (values,weights,1,2,2,0,0,0,65535),(values,weights,1,0,5,0,0,2,65535)])

def expected(values,weights,kind,start,end,num,den,upper,dest):
    slots=[101,102,103,-456]
    if kind:
        num,den=1,2
    if len(values)!=len(weights) or not 0<=start<end<=len(values) or not 1<=den<=65536 or not 0<=num<=den or upper not in (0,1) or not 0<=dest<=65535:
        return [-1,*slots]
    window=weights[start:end]
    if any(not 0<=weight<=65535 for weight in window):
        return [-2,*slots]
    total=sum(window)
    if total==0:
        return [-3,*slots]
    position=Fraction((total-1)*num,den)
    rank=ceil(position) if upper else floor(position)
    cumulative=0
    for value,weight in sorted(zip(values[start:end],window)):
        cumulative+=weight
        if cumulative>rank:
            result=value
            break
    if dest in (0,1,65534,65535):
        slots[(0,1,65534,65535).index(dest)]=result
    return [1,*slots]

def record(values,weights,kind,start,end,num,den,upper,dest):
    header=struct.pack("<HHBqqqqqq",len(values),len(weights),kind,start,end,num,den,upper,dest)+bytes(7)
    return (header+struct.pack("<256q",*values,*([0]*(256-len(values))))+
            struct.pack("<256q",*weights,*([0]*(256-len(weights)))))

for i in range(0,len(cases),15):
    batch=cases[i:i+15]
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
print(f"PASS: {len(cases)} exact weighted ranks ({accepted} admitted, {len(cases)-accepted} refused), output and scratch guards checked")
