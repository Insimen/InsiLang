#!/usr/bin/env python3
"""Independent stable-sort oracle over ordinary synthetic score vectors."""
import itertools
import random
import struct
import subprocess
import sys

MIN=-(1<<63)
MAX=(1<<63)-1
cases=[]
for n in range(1,6):
    for scores in itertools.product((MIN,0,MAX),repeat=n):
        for k in range(n+1):
            for direction in (0,1):
                cases.append((scores,0,n,k,direction))
rng=random.Random(74193)
for _ in range(180):
    n=rng.randrange(1,257)
    scores=[rng.choice((MIN,MAX,-1,0,1,rng.randint(MIN,MAX))) for _ in range(n)]
    start=rng.randrange(n+1)
    end=rng.randrange(start,n+1)
    cases.append((scores,start,end,rng.randrange(end-start+1),rng.randrange(2)))
for scores in ([MIN]*256,[MAX]*256,list(range(256)),list(range(255,-1,-1)),[MIN,MAX]*128):
    for k in (0,1,2,127,128,255,256):
        for direction in (0,1):
            cases.append((scores,0,256,k,direction))
scores=[MIN,7,7,-4,MAX]
for start,end,k,direction in [(-1,5,2,0),(3,2,0,0),(0,6,2,1),(0,5,6,1),(0,5,-1,0),
                                (0,5,1,2),(0,5,1,255),(MIN,5,0,0),(0,MAX,0,1),
                                (0,5,MAX,0),(0,5,MIN,1),(0,5,257,1)]:
    cases.append((scores,start,end,k,direction))

def expected(scores,start,end,k,direction):
    if not 0<=start<=end<=len(scores) or not 0<=k<=end-start or direction not in (0,1):
        return [-1,91,92]+[-999]*256
    # Python sort is stable even with reverse=True; absolute indices
    # begin in original source order before sorting.
    ordered=sorted(range(start,end),key=lambda i:scores[i],reverse=bool(direction))[:k]
    return [1,91,92]+ordered+[-999]*(256-k)

def record(scores,start,end,k,direction):
    header=struct.pack("<HqqqB",len(scores),start,end,k,direction)+bytes(6)
    return header+struct.pack("<256q",*scores,*([0]*(256-len(scores))))

for i in range(0,len(cases),24):
    batch=cases[i:i+24]
    data=b"".join(record(*c) for c in batch)
    got=subprocess.run(sys.argv[1:],input=data,capture_output=True,check=True).stdout
    rows=[expected(*c) for c in batch]
    want=b"".join(("\t".join(map(str,row))+"\n").encode() for row in rows)
    if got != want:
        for n,(actual,desired) in enumerate(zip(got.splitlines(),want.splitlines())):
            if actual!=desired:
                raise AssertionError((batch[n],actual[:200],desired[:200]))
        raise AssertionError((len(got),len(want)))
accepted=sum(expected(*c)[0]==1 for c in cases)
print(f"PASS: {len(cases)} exact rank cases ({accepted} admitted, {len(cases)-accepted} refused), all 256 output slots and adjacent guards checked")
