#!/usr/bin/env python3
"""Deterministic independent RFC 6455 structural frame oracle.
Runs only a locally compiled batch driver (native or WASI); no networking.
"""
import random
import sys
sys.dont_write_bytecode = True
from wasi_batch import invoke_cases, oracle_command

def oracle(data, start, cap, role):
    if role not in (0, 1) or not 0 <= start <= len(data) or not 0 <= cap <= 65536:
        return "-2"
    data=data[start:]
    if len(data) < 2:
        return "-1"
    first, second = data[:2]
    fin = first >> 7
    opcode = first & 15
    masked = second >> 7
    indicator = second & 127
    if first & 112 or opcode not in (0, 1, 2, 8, 9, 10) or masked != role:
        return "-2"
    if opcode >= 8 and (not fin or indicator > 125):
        return "-2"
    extra = 0 if indicator < 126 else 2 if indicator == 126 else 8
    if len(data) < 2+extra:
        return "-1"
    length = indicator if not extra else int.from_bytes(data[2:2+extra], "big")
    if (indicator == 126 and length < 126) or (indicator == 127 and not 65536 <= length < 2**63):
        return "-2"
    if opcode == 8 and length == 1:
        return "-2"
    if length > cap:
        return "-3"
    header = 2+extra+4*masked
    if len(data) < header+length:
        return "-1"
    meta = length*1024+header*64+opcode*4+fin*2+masked
    if length == 0:
        return f"{meta} 0"
    payload = data[header:header+length]
    if masked:
        key=data[header-4:header]
        return f"{meta} {payload[0]^key[0]} {payload[-1]^key[(length-1)%4]}"
    return f"{meta} {payload[0]} {payload[-1]}"

def wire(op, fin, mask, payload, *, declared=None, indicator=None, rsv=0, key=b"\x37\xfa\x21\x3d"):
    size = len(payload) if declared is None else declared
    if indicator is None:
        indicator = size if size < 126 else 126 if size < 65536 else 127
    ext=b"" if indicator < 126 else size.to_bytes(2 if indicator==126 else 8,"big")
    header=bytes([(fin<<7)|rsv|op,(mask<<7)|indicator])+ext
    if mask:
        return header+key+bytes(v^key[i%4] for i,v in enumerate(payload))
    return header+payload

def main():
    command, in_process=oracle_command(sys.argv[1:])
    rng=random.Random(6455)
    cases=[]
    def add(data, start=0,cap=65536,role=1):
        cases.append((data,start,cap,role))
    # All base header bit combinations, independently vary mask and role.
    for fin in (0,1):
        for op in range(16):
            for rsv in (0,16,32,64,112):
                for mask in (0,1):
                    add(wire(op,fin,mask,b"a",rsv=rsv),role=mask)
    # Canonical thresholds, close/control constraints, incomplete prefixes.
    for size in (0,1,2,7,124,125,126,127,128,255,256,257,4096,65000):
        payload=rng.randbytes(size)
        for mask in (0,1):
            for op in (0,1,2,8,9,10):
                if size>4096 and op not in (1,2):continue
                data=wire(op,1,mask,payload)
                for cap in (max(0,size-1),size,65536):
                    add(data,cap=cap,role=mask)
                if size<300:
                    for cut in (0,1,2,3,4,5,6,7,8,9,len(data)-1):
                        if 0<=cut<len(data):add(data[:cut],role=mask)
    for mask in (0,1):
        for size in (0,1,125,126,65535,65536,65537,2**32,2**63-1,2**63,2**64-1):
            add(wire(2,1,mask,b"",declared=size,indicator=127),role=mask)
        for size in (0,1,125,126,65535):
            add(wire(2,1,mask,b"",declared=size,indicator=126),role=mask)
    # Random raw bytes plus valid offset frames with trailing concatenated data.
    for i in range(300):
        raw=rng.randbytes(rng.randrange(0,180))
        add(raw,cap=rng.randrange(0,65537),role=rng.randrange(0,3),start=rng.randrange(0,len(raw)+2))
        mask=rng.randrange(2); prefix=rng.randbytes(rng.randrange(0,10))
        body=rng.randbytes(rng.randrange(0,180))
        fr=wire(rng.choice([0,1,2,8,9,10]),rng.randrange(2),mask,body,key=rng.randbytes(4))
        add(prefix+fr+rng.randbytes(rng.randrange(0,20)),start=len(prefix),role=mask)
    add(b"",cap=65537);add(b"",start=1);add(b"",role=2)
    pairs=[]; total=2
    runs=[]
    def flush():
        if not pairs:return
        payload=len(pairs).to_bytes(2,"big")+b"".join(x[0] for x in pairs)
        expected="".join(x[1]+"\n" for x in pairs).encode()
        runs.append((payload, expected, [x[2] for x in pairs]))
        pairs.clear()
    for data,start,cap,role in cases:
        packet=bytes([role])+cap.to_bytes(3,"big")+start.to_bytes(3,"big")+len(data).to_bytes(3,"big")+data
        if len(pairs)>=128 or total+len(packet)>65536:
            flush();total=2
        assert total+len(packet)<=65536
        pairs.append((packet,oracle(data,start,cap,role),(data[:32].hex(),start,cap,role,len(data))))
        total+=len(packet)
    flush()
    actual=invoke_cases(command,[run[0] for run in runs],timeout=30,in_process=in_process)
    checked=0
    for (_,expected,labels),r in zip(runs,actual):
        if r.returncode or r.stdout!=expected or r.stderr:
            actual_lines=r.stdout.decode(errors="replace").splitlines()
            want=expected.decode().splitlines()
            for i,(a,b) in enumerate(zip(actual_lines,want)):
                if a!=b:raise AssertionError((i,a,b,labels[i]))
            raise AssertionError((r.returncode,r.stderr,len(actual_lines),len(want)))
        checked+=len(labels)
    if checked!=len(cases):raise AssertionError("Incomplete frame oracle.")
    print(f"PASS: {len(cases)} deterministic independent frame cases.")
if __name__=="__main__":
    main()
