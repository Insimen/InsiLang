#!/usr/bin/env python3
"""Independent ordinary CSV fixture oracle; library logic is InsiLang."""
import csv
import io
import os
import random
import subprocess
import sys

def table_bytes(rows, newline="\r\n", quoting=csv.QUOTE_MINIMAL):
    stream = io.StringIO(newline="")
    writer = csv.writer(stream, lineterminator=newline, quoting=quoting)
    writer.writerows([[field.decode("latin1") for field in row] for row in rows])
    return stream.getvalue().encode("latin1")

def record_oracle(data):
    # A physical empty record is explicitly defined as one empty field.
    stream = io.StringIO(data.decode("latin1"), newline="")
    result = bytearray()
    for row in csv.reader(stream, strict=True):
        fields = [f.encode("latin1") for f in row] or [b""]
        result += f"R{len(fields)}\n".encode()
        for field in fields:
            result += f"{len(field)}:".encode() + field + b"\n"
    return bytes(result)

def valid_tables():
    yield b""
    yield b"sku,quantity,price\r\nA-1,2,1250\n"
    yield b","
    yield b"a,"
    yield b",,\r\n"
    yield b"\r\n\n"
    yield b'""'
    yield b'"","",\n'
    yield b'"A,1",3\r\n"B""2","line\r\nvalue"\n'
    yield b'"x\ry\nz","a\tb",\xff'
    yield b'"""quoted"""'
    yield b'"""""",x'
    yield b"," * 63
    yield b"A" * 4096
    yield b'"' + b'""' * 4096 + b'"'
    # Record size includes its delimiter. The two LF records below fill the
    # complete 65,536-byte admitted source view without a partial row.
    base = b",".join([b"A"*4096]*7+[b"B"*4089])
    assert len(base) == 32768
    yield base
    yield base[:-1] + b"\n"
    yield base[:-2] + b"\r\n"
    yield (base[:-1] + b"\n") * 2
    yield b"ID,1\n" * 4096
    yield b"\n" * 65536
    rng = random.Random(4180)
    alphabet = b'ABCabc123,": \t\r\n\xe9\xff'
    for case in range(28):
        rows = []
        for _ in range(rng.randrange(1,8)):
            rows.append([bytes(rng.choice(alphabet) for _ in range(rng.randrange(0,40)))
                         for _ in range(rng.randrange(1,12))])
        # QUOTE_ALL gives an independent writer for valid quoted fields even
        # when a LF-only record contains embedded bare CR.
        data = table_bytes(rows, "\r\n" if case%2 else "\n", csv.QUOTE_ALL)
        if case%3 == 0:
            data = data[:-2] if case%2 else data[:-1]
        yield data

def invalid_tables():
    for data in (b'"', b'"abc', b'a"b', b'"a"x', b'"a" ', b'a\r',
                 b'a\rb', b'"a",b\rX', b'"a""', b'"a\x00b"',
                 b'a\x01b', b'a\x7fb', b'"a\x7fb"',
                 b'"a"\t', b'a,"b"c'):
        yield data,2,0
        yield b"ok\r\n"+data,2,4
    yield b","*64,3,0
    yield b"A"*4097,3,0
    yield b'"'+b'""'*4097+b'"',3,0
    base=b",".join([b"A"*4096]*7+[b"B"*4089])
    yield base+b"x",3,0
    yield base[:-1]+b"\r\n",3,0
    yield b"ok\n"+base+b"x",3,3

def field_oracle(data):
    if any(c in data for c in b',"\r\n'):
        return b'"'+data.replace(b'"',b'""')+b'"'
    return data

def valid_fields():
    yield b""
    yield b"ordinary"
    yield b"A-1"
    yield b","
    yield b'"'
    yield b"\r"
    yield b"\n"
    yield b"\t"
    yield b"\xff"
    yield b"a,b\r\n\t\"c"
    yield b"x"*4096
    yield b'"'*4096
    rng=random.Random(4181)
    alphabet=b'a1,"\r\n\t\xe9 '
    for _ in range(24):
        yield bytes(rng.choice(alphabet) for _ in range(rng.randrange(0,128)))

def run(command, data):
    r = subprocess.run(command, input=data, capture_output=True, timeout=20)
    return r.returncode, r.stdout, r.stderr

def main():
    runner, read, write = sys.argv[1:-2], sys.argv[-2], sys.argv[-1]
    if hasattr(os, "sched_getaffinity"):
        os.sched_setaffinity(0,{min(os.sched_getaffinity(0))})
    good=bad=encoded=bad_encoded=0
    for data in dict.fromkeys(valid_tables()):
        expected=(0,record_oracle(data),b"")
        actual=run(runner+[read],data)
        assert actual==expected,(data[:100],actual[:2],expected[:2])
        good+=1
    for data,code,offset in invalid_tables():
        expected=(2,b"",f"CSV-E{code} at {offset}\n".encode())
        actual=run(runner+[read],data)
        assert actual==expected,(data[:100],actual,expected)
        bad+=1
    for data in dict.fromkeys(valid_fields()):
        expected=(0,field_oracle(data),b"")
        actual=run(runner+[write],data)
        assert actual==expected,(data[:100],actual[:2],expected[:2])
        encoded+=1
    for data,code in ((b"\x00",2),(b"a\x01",2),(b"\x7f",2),(b"x"*4097,3)):
        expected=(2,b"",f"CSV-E{code}\n".encode())
        actual=run(runner+[write],data)
        assert actual==expected,(data[:100],actual,expected)
        bad_encoded+=1
    print(f"PASS: {good} exact CSV table reads, {bad} syntax/limit refusals, {encoded} exact field writes, {bad_encoded} write refusals.")

if __name__=="__main__":
    main()
