#!/usr/bin/env python3
"""Independent Python datetime oracle for exact UTC-seconds semantics."""
from datetime import datetime, timedelta, timezone
import random
import re
import struct
import sys

sys.dont_write_bytecode = True
from wasi_batch import invoke_cases, oracle_command

EPOCH = datetime(1970, 1, 1, tzinfo=timezone.utc)
MINIMUM = -62135596800
MAXIMUM = 253402300799
INVALID = MINIMUM - 1
INT_MIN = -(2**63)
INT_MAX = 2**63 - 1
PATTERN = rb"[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z"


def format_stamp(date):
    return (f"{date.year:04d}-{date.month:02d}-{date.day:02d}T"
            f"{date.hour:02d}:{date.minute:02d}:{date.second:02d}Z").encode()


def epoch_of(parts):
    try:
        d = datetime(*parts, tzinfo=timezone.utc) - EPOCH
        return d.days*86400+d.seconds
    except (ValueError, OverflowError):
        return INVALID


def parse_stamp(text):
    if not re.fullmatch(PATTERN, text):
        return INVALID
    return epoch_of(tuple(int(text[a:b]) for a,b in
                          ((0,4),(5,7),(8,10),(11,13),(14,16),(17,19))))


def show(seconds):
    if not MINIMUM <= seconds <= MAXIMUM:
        return str(INVALID).encode()+b"\n"
    date = EPOCH+timedelta(seconds=seconds)
    fields = (date.year,date.month,date.day,date.hour,date.minute,date.second)
    stamp = format_stamp(date)
    return (str(seconds).encode()+b"\n"+",".join(map(str,fields)).encode()+b"\n"
            +stamp+b"\n"+stamp+b"\n")


def packet(mode,*values):
    return mode+struct.pack(">"+"q"*len(values),*values)


def corpus():
    """Return labeled input + independently expected exit, output, stderr."""
    cases = []
    def add(label, data, want, exit_code=0, err=b""):
        cases.append((label,data,(exit_code,want,err)))

    rng=random.Random(1970)
    edges=[MINIMUM,MINIMUM+1,MINIMUM+86399,MINIMUM+86400,
           -172801,-172800,-172799,-86401,-86400,-86399,-2,-1,0,1,2,86399,
           86400,86401,2147483647,2147483648,MAXIMUM-86400,MAXIMUM-1,MAXIMUM]
    epochs=edges+[rng.randint(MINIMUM,MAXIMUM) for _ in range(100)]
    for seconds in epochs:
        date=EPOCH+timedelta(seconds=seconds)
        fields=(date.year,date.month,date.day,date.hour,date.minute,date.second)
        want=show(seconds)
        add(("epoch",seconds),packet(b"E",seconds),want)
        add(("civil",fields),packet(b"C",*fields),want)
        add(("text",seconds),b"T"+format_stamp(date),want)
    for year in (1,4,100,400,1582,1600,1700,1800,1900,1970,2000,2100,2400,9999):
        for fields in ((year,2,28,23,59,59),(year,2,29,0,0,0),(year,3,1,0,0,0)):
            add(("calendar",fields),packet(b"C",*fields),show(epoch_of(fields)))
    for i in range(6):
        for value in (INT_MIN,INT_MAX,-1,0,1,60,10000):
            fields=[2024,2,29,23,59,59]
            fields[i]=value
            add(("civil field",i,value),packet(b"C",*fields),show(epoch_of(fields)))
    for text in (b"",b"2024-02-29",b"2024-02-29T23:59:60Z",b"1900-02-29T00:00:00Z",
                 b"2000-04-31T00:00:00Z",b"0000-01-01T00:00:00Z",b"10000-01-01T00:00:00Z",
                 b"2024-00-01T00:00:00Z",b"2024-13-01T00:00:00Z",b"2024-01-00T00:00:00Z",
                 b"2024-01-01T24:00:00Z",b"2024-01-01T00:60:00Z",b"2024-01-01T00:00:00+00:00",
                 b"2024-01-01T00:00:00.0Z",b"2024-01-01t00:00:00z",b"2024-01-01T00:00:00Z ",
                 b" 2024-01-01T00:00:00Z",b"2024-01-01T00:00:00Z\x00"):
        add(("bad text",text),b"T"+text,show(parse_stamp(text)))
    base=b"2024-02-29T23:59:59Z"
    for i in range(len(base)):
        for replacement in b"\x00\xffx +-":
            text=base[:i]+bytes([replacement])+base[i+1:]
            add(("text byte",i,replacement),b"T"+text,show(parse_stamp(text)))
    for seconds in [MINIMUM-1,MAXIMUM+1,INT_MIN,INT_MAX]:
        add(("invalid epoch",seconds),packet(b"E",seconds),show(INVALID))
        add(("invalid inverse",seconds),packet(b"F",seconds),b"",2,b"UTC epoch outside supported dates.\n")
    for seconds in (MINIMUM,MINIMUM+1,-86400,-1,0,1,86400,MAXIMUM-1,MAXIMUM,INT_MIN,INT_MAX):
        for delta in (INT_MIN,INT_MAX,-86400,-1,0,1,86400,MINIMUM,MAXIMUM):
            shifted = seconds+delta if MINIMUM<=seconds<=MAXIMUM else INVALID
            add(("shift",seconds,delta),packet(b"S",seconds,delta),show(shifted))
    for _ in range(100):
        seconds=rng.randint(MINIMUM,MAXIMUM)
        delta=rng.randint(-10**12,10**12)
        add(("random shift",seconds,delta),packet(b"S",seconds,delta),show(seconds+delta))
    add("invalid write guards",b"G",b"Q"*24)
    add("highest output offset",b"H",b"\x00"*(1048576-20)+b"1970-01-01T00:00:00Z")
    return cases


def main():
    command,in_process=oracle_command(sys.argv[1:])
    cases=corpus()
    checked=0
    for (label,data,expected),actual in zip(cases,invoke_cases(command,[c[1] for c in cases],in_process=in_process)):
        result=(actual.returncode,actual.stdout,actual.stderr)
        if result!=expected:
            raise AssertionError((label,expected[:1],expected[1][:120],result[:1],result[1][:120],result[2]))
        checked+=1
    if checked!=len(cases):
        raise AssertionError(("Incomplete UTC oracle",checked,len(cases)))
    print(f"PASS: {checked} independent UTC conversion, strict text, signed arithmetic and writer guard cases.")


if __name__=="__main__":
    main()
