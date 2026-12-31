#!/usr/bin/env python3
"""Independent exact integer threshold oracle for ordinary synthetic analytics."""
import os
import random
import struct
import subprocess
import sys

SENTINEL=(123,-456)
MIN32=-(1<<31)
MAX32=(1<<31)-1

def oracle(values,first,end,cut,inclusive,lo,hi):
    if first<0 or end<first or end>len(values) or inclusive not in (0,1) or not lo<=cut<=hi:
        return (-1,*SENTINEL)
    window=values[first:end]
    if any(v<lo or v>hi for v in window):
        return (-2,*SENTINEL)
    chosen=[v for v in window if v>cut or inclusive and v==cut]
    return 1,len(chosen),sum(chosen)

def line(values):
    return b"\t".join(str(v).encode() for v in values)+b"\n"

def byte_cases():
    values=bytes(range(256))
    for cut in (0,1,127,128,254,255):
        for inclusive in (0,1):
            yield values,0,len(values),cut,inclusive
    yield b"",0,0,0,0
    yield b"",0,0,255,1
    yield values,10,10,128,1
    yield values,128,256,127,0
    yield values,256,256,0,0
    yield values,100,50,0,0
    yield values,0,257,0,0
    yield values,257,257,0,0
    yield values,0,256,0,2
    yield bytes([255])*65530,0,65530,255,1
    yield bytes([0])*65530,0,65530,0,1
    rng=random.Random(2026)
    for _ in range(24):
        size=rng.randrange(0,2048)
        data=rng.randbytes(size)
        start=rng.randrange(size+1)
        end=rng.randrange(start,size+1)
        yield data,start,end,rng.randrange(256),rng.randrange(2)

def int_cases():
    values=[MIN32,-10,-2,-1,0,1,2,10,MAX32]
    for cut in (MIN32,-1,0,1,MAX32):
        for inclusive in (0,1):
            yield values,0,len(values),cut,inclusive
    # Portable vectors are nonempty; test empty half-open ranges on a
    # valid vector instead of constructing an unavailable empty vector.
    yield [0],0,0,0,0
    yield values,2,2,0,1
    yield values,0,3,-20,1
    yield values,0,10,0,0
    yield values,5,2,0,0
    yield values,0,9,0,2
    yield values,0,9,MIN32-1,0
    yield values,0,9,MAX32+1,1
    yield values,0,9,-(1<<63),0
    yield values,0,9,(1<<63)-1,1
    yield [MAX32]*256,0,256,MAX32,1
    yield [MIN32]*256,0,256,MIN32,1
    yield [MIN32,MAX32]*128,0,256,MIN32,1
    for invalid in (MIN32-1,MAX32+1,-(1<<63),(1<<63)-1):
        yield [1,2,invalid],0,3,0,0
        yield [invalid,1,2],1,3,0,1
        yield [invalid],0,1,MAX32,0
        yield [invalid],0,0,0,1
        yield [invalid],0,2,0,1
    rng=random.Random(2027)
    for _ in range(28):
        size=rng.randrange(1,257)
        data=[rng.randrange(MIN32,MAX32+1) for _ in range(size)]
        start=rng.randrange(size+1)
        end=rng.randrange(start,size+1)
        yield data,start,end,rng.randrange(MIN32,MAX32+1),rng.randrange(2)

def run(command,data,expected):
    r=subprocess.run(command,input=data,capture_output=True,timeout=15)
    assert r.returncode==0 and not r.stderr and r.stdout==expected,(data[:30],r.returncode,r.stdout,r.stderr,expected)

def main():
    runner=sys.argv[1:-4]
    byte,intprog,maxprog,allprog=sys.argv[-4:]
    if hasattr(os,'sched_getaffinity'):
        os.sched_setaffinity(0,{min(os.sched_getaffinity(0))})
    valid=refused=0
    for data,start,end,cut,inclusive in byte_cases():
        expected=oracle(data,start,end,cut,inclusive,0,255)
        frame=struct.pack('<BBHH',cut,inclusive,start,end)+data
        run(runner+[byte],frame,line(expected))
        valid+=expected[0]==1; refused+=expected[0]<0
    for data,start,end,cut,inclusive in int_cases():
        expected=oracle(data,start,end,cut,inclusive,MIN32,MAX32)
        frame=struct.pack('<qBHH',cut,inclusive,start,end)+b''.join(struct.pack('<q',v) for v in data)
        run(runner+[intprog],frame,line(expected))
        valid+=expected[0]==1; refused+=expected[0]<0
    for data in (bytes([255])*65536,bytes(65536),bytes(range(256))*256):
        run(runner+[maxprog],data,line((len(data),sum(data))))
    data=bytes(range(256))
    expected=b''.join(line(oracle(data,0,256,cut,inclusive,0,255)[1:]) for cut in range(256) for inclusive in (0,1))
    run(runner+[allprog],data,expected)
    print(f'PASS: {valid} exact ranged summaries, {refused} explicit refusals with unchanged results; 3 maximum inputs and 512 exhaustive byte-threshold summaries.')

if __name__=='__main__':
    main()
