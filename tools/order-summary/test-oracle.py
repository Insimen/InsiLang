#!/usr/bin/env python3
"""Independent integer and input-contract oracle for synthetic fixtures."""
import os
import random
import re
import subprocess
import sys

HEADER = b"inventory-v1"
OUTPUT = b"order-summary-v1\nrows\trequested_units\tfilled_units\tbackorder_units\tordered_minor\tfillable_minor\n"

def error(code, line):
    return 2, b"", f"INVENTORY-E{code} line {line}\n".encode()

def rows(data):
    parts = data.split(b"\n")
    result = [p[:-1] if p.endswith(b"\r") else p for p in parts[:-1]]
    if not data.endswith(b"\n"):
        result.append(parts[-1])
    return result

def decimal(value, cap, minimum=0):
    if not re.fullmatch(rb"[0-9]{1,10}", value):
        return None
    number = int(value)
    return number if minimum <= number <= cap else None

def expected(data):
    if len(data) > 32768:
        return error(2, 0)
    lines = rows(data)
    if not lines or lines[0] != HEADER:
        return error(1, 1)
    seen = set()
    requested = filled = backorder = ordered = fillable = 0
    for i, line in enumerate(lines[1:], 2):
        if len(seen) == 128:
            return error(20, i)
        fields = line.split(b"\t")
        if len(fields) != 4:
            return error(10, i)
        sku, quantity, stock, price = fields
        if not re.fullmatch(rb"[A-Z0-9_-]{1,32}", sku):
            return error(11, i)
        q = decimal(quantity, 1000, 1)
        if q is None:
            return error(12, i)
        s = decimal(stock, 1000000)
        if s is None:
            return error(13, i)
        p = decimal(price, 1000000000)
        if p is None:
            return error(14, i)
        if sku in seen:
            return error(15, i)
        seen.add(sku)
        f = min(q, s)
        requested += q
        filled += f
        backorder += q - f
        ordered += q * p
        fillable += f * p
    values = (len(seen), requested, filled, backorder, ordered, fillable)
    return 0, OUTPUT + b"\t".join(str(x).encode() for x in values) + b"\n", b""

def batch(lines, newline=b"\n", final=True):
    return newline.join([HEADER, *lines]) + (newline if final else b"")

def fixture_cases():
    yield b""
    yield HEADER
    yield HEADER + b"\n"
    yield HEADER + b"\r\n"
    yield HEADER + b"\r"
    yield b"inventory-v2\n"
    yield b"inventory-v1\t\n"
    yield batch([b"ITEM\t1\t0\t0"])
    yield batch([b"ITEM\t1\t1\t010"], b"\r\n", False)
    yield batch([b"X"*32 + b"\t0000001000\t0001000000\t1000000000"])
    yield batch([b"X"*33 + b"\t1\t1\t1"])
    yield batch([b"ITEM\t1\t1\t1", b"ITEM\t2\t1\t1"])
    yield batch([b"ITEM\t1\t1\t1", b"ITEM_\t2\t1\t1"])
    for invalid in (b"", b"ITEM", b"ITEM\t1\t1", b"ITEM\t1\t1\t1\t",
                    b"\t1\t1\t1", b"lower\t1\t1\t1", b"BAD SKU\t1\t1\t1",
                    b"ITEM\t0\t1\t1", b"ITEM\t-1\t1\t1", b"ITEM\t1001\t1\t1",
                    b"ITEM\t00000000001\t1\t1", b"ITEM\t1\t-1\t1", b"ITEM\t1\t1000001\t1",
                    b"ITEM\t1\t1\t-1", b"ITEM\t1\t1\t1000000001",
                    b"ITEM\t1\t1\t", b"ITEM\t1\t1\t1\r\r",
                    b"ITEM\t1\t\x001\t1", b"\xff\t1\t1\t1"):
        yield batch([invalid])
        yield batch([b"FIRST\t1\t1\t1", invalid])
    maximum = [f"SKU-{i}\t1000\t1000000\t1000000000".encode() for i in range(128)]
    yield batch(maximum)
    yield batch(maximum + [b"EXTRA\t1\t1\t1"])
    yield batch(maximum[:-1] + [maximum[0]])
    yield HEADER + b"\n" + b"x" * (32768 - len(HEADER) - 1)
    yield HEADER + b"\n" + b"x" * (32769 - len(HEADER) - 1)
    rng = random.Random(12067)
    for test in range(24):
        count = rng.randrange(1,129)
        lines = [f"P-{test}-{i}\t{rng.randrange(1,1001)}\t{rng.randrange(0,1300)}\t{rng.randrange(0,1000000001)}".encode() for i in range(count)]
        yield batch(lines, b"\r\n" if test%2 else b"\n", bool(test%3))
    # All requested units may be backordered, with zero fillable value.
    yield batch([b"NONE\t1000\t0\t1000000000",b"FREE\t1\t0\t0"])

def main():
    if hasattr(os, "sched_getaffinity"):
        os.sched_setaffinity(0, {min(os.sched_getaffinity(0))})
    native, runner, wasm = sys.argv[1:]
    cases = list(dict.fromkeys(fixture_cases()))
    for command in ([native], [runner, wasm]):
        success = refused = 0
        for data in cases:
            wanted = expected(data)
            actual = subprocess.run(command, input=data, capture_output=True, timeout=15)
            got = (actual.returncode, actual.stdout, actual.stderr)
            assert got == wanted, (data[:200], got, wanted)
            success += wanted[0] == 0
            refused += wanted[0] == 2
        print(f"PASS: {success} exact integer reports and {refused} explicit input refusals.")
if __name__ == "__main__":
    main()
