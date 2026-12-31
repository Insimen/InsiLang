#!/usr/bin/env python3
"""Independent exact integer oracle, synthetic records only."""
import json, random, subprocess, sys
from pathlib import Path

catalog = {101: (125, 30), 202: (400, 100), 303: (123456, 1000), 404: (999999999, 10000)}
command = sys.argv[1:]

def encode(value):
    return json.dumps(value,separators=(',',':')).encode()

def invoke(raw):
    return subprocess.run(command,input=raw,capture_output=True,timeout=10)

def oracle(ops):
    quantities={key:0 for key in catalog}
    for ident,delta in ops:
        price,stock=catalog[ident]
        quantities[ident]+=delta
        assert 0<=quantities[ident]<=stock
    items=[dict(id=i,quantity=q,unit_cents=catalog[i][0],line_cents=q*catalog[i][0])
           for i,q in sorted(quantities.items()) if q]
    return dict(operation_count=len(ops),quantity=sum(quantities.values()),
                total_cents=sum(x['line_cents'] for x in items),items=items)

def journal(ops,total=None):
    return dict(operations=[dict(id=i,delta=d) for i,d in ops],
                expected_total_cents=oracle(ops)['total_cents'] if total is None else total)

def valid(ops):
    expected=encode(oracle(ops))+b'\n'
    actual=invoke(encode(journal(ops)))
    assert (actual.returncode,actual.stdout,actual.stderr)==(0,expected,b''),actual

def invalid(raw):
    actual=invoke(raw)
    assert actual.returncode==2 and actual.stdout==b'' and actual.stderr,actual

# The checked-in run fixture must match the independent oracle and README.
fixture=Path(__file__).with_name('session.json').read_bytes()
fixture_ops=[(303,2),(101,3),(303,-1),(202,2)]
fixture_result=invoke(fixture)
assert (fixture_result.returncode,fixture_result.stdout,fixture_result.stderr)==(0,encode(oracle(fixture_ops))+b'\n',b'')
assert fixture_result.stdout.rstrip().decode() in Path(__file__).with_name('README.md').read_text()
# Empty/reset, repeated item, varying order, maximum capacity and total.
valid([])
valid([(404,10),(101,2),(404,-9),(303,7),(202,2),(101,-1)])
valid([(303,2),(101,1),(303,-2),(101,-1)])
valid([(i,stock) for i,(_,stock) in catalog.items()])
valid([(101,1),(101,-1)]*64)
rng=random.Random(2027)
for count in (1,2,17,63,128):
    for _ in range(2):
        ops=[]; quantities={i:0 for i in catalog}
        for _ in range(count):
            ident=rng.choice(list(catalog)); stock=catalog[ident][1]
            delta=rng.choice([d for d in (-quantities[ident],stock-quantities[ident],1,-1) if d and 0<=quantities[ident]+d<=stock])
            ops.append((ident,delta)); quantities[ident]+=delta
        valid(ops)
# Journal order may differ, but the same final state has identical row order.
valid([(404,1),(101,1)])
valid([(101,1),(404,1)])
for ops in ([(101,-1)],[(101,31)],[(202,100),(202,1)],[(404,10000),(404,-10001)],[(0,1)],[(405,1)],[(101,0)],[(101,2**63)],[(101,-2**63)],[(101,1.0)],[(True,1)],[(101,True)],[(101,1)]*129):
    invalid(encode(journal(ops,0)))
for raw in (b'',b'null',b'{}',b'{"operations":[],"expected_total_cents":0,"unknown":0}',
            b'{"operations":[],"operations":[]}',b'{"operations":[],"expected_total_cents":0.0}',
            b'{"operations":[],"expected_total_cents":1e0}',b'{"operations":[],"expected_total_cents":1}',
            b'{"operations":[],"expected_total_cents":9223372036854775808}',
            b'{"operations":[],"expected_total_cents":10000123489751}',
            b'{"operations":[{"id":101,"id":202}],"expected_total_cents":0}',
            b'{"operations":[{"id":101,"delta":1,"extra":1}],"expected_total_cents":125}',
            b'{"operations":[{"id":101,"delta":"1"}],"expected_total_cents":125}',
            b'{"operations":[{"id":101,"delta":1},{"id":101,"delta":-2}],"expected_total_cents":0}',
            b'{"operations":[],"expected_total_cents":0}'+b' '*16384):
    invalid(raw)
# Exactly bounded document, no trimming or truncation of bigger input.
base=encode(journal([])); exact=base+b' '*(16384-len(base))
r=invoke(exact); assert (r.returncode,r.stdout,r.stderr)==(0,encode(oracle([]))+b'\n',b'')
invalid(exact+b' ')
print('PASS: offline cart exact reconciled totals, sorted rows, 128-operation and 16 KiB bounds, stock extrema, independent journal oracle, refusal without output.')
