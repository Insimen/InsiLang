#!/usr/bin/env python3
"""Independent synthetic inventory reference; never reads external/customer data."""
import json
import os
import pathlib
import random
import subprocess
import sys

VERSION = 'inventory-reconcile-v1'


def encode(records):
    return json.dumps({'version': VERSION, 'records': records}, separators=(',', ':')).encode()


def entry(sku, event, units):
    return {'sku': sku, 'event': event, 'units': units}


def oracle(records):
    rows = {}
    for r in records:
        key, event, units = r['sku'], r['event'], r['units']
        if event == 'OPEN':
            assert key not in rows
            rows[key] = {'opening': units, 'received': 0, 'sold': 0, 'counted': None}
            continue
        row = rows[key]
        assert row['counted'] is None
        if event == 'RECEIVE':
            row['received'] += units
        elif event == 'SALE':
            assert row['opening'] + row['received'] - row['sold'] >= units
            row['sold'] += units
        else:
            assert event == 'CLOSE'
            row['counted'] = units
    items = []
    for key, row in sorted(rows.items()):
        assert row['counted'] is not None
        expected = row['opening'] + row['received'] - row['sold']
        items.append({'sku': key, 'opening': row['opening'], 'received': row['received'],
                      'sold': row['sold'], 'expected': expected, 'counted': row['counted'],
                      'variance': row['counted'] - expected})
    totals = {'skus': len(items)}
    for field in ('opening', 'received', 'sold', 'expected', 'counted', 'variance'):
        totals[field] = sum(item[field] for item in items)
    totals.update(matched_skus=sum(item['variance'] == 0 for item in items),
                  shortage_skus=sum(item['variance'] < 0 for item in items),
                  overage_skus=sum(item['variance'] > 0 for item in items),
                  shortage_units=sum(max(0, -item['variance']) for item in items),
                  overage_units=sum(max(0, item['variance']) for item in items))
    return (json.dumps({'version': VERSION, 'items': items, 'totals': totals}, separators=(',', ':'))+'\n').encode()


def random_workload(rng, count, max_four=False):
    ids = rng.sample(range(1, 2147483647), count)
    pending = []
    for sku in ids:
        opening = rng.randrange(0, 1000001)
        stock = opening
        events = [entry(sku, 'OPEN', opening)]
        rounds = 1 if max_four else rng.randrange(0, 4)
        for _ in range(rounds):
            receipt = rng.randrange(1, 1000001)
            stock += receipt
            events.append(entry(sku, 'RECEIVE', receipt))
            sale = rng.randrange(1, min(stock, 1000000) + 1)
            stock -= sale
            events.append(entry(sku, 'SALE', sale))
        observed = min(stock, 1000000)
        # Independent shortages, overages, and equal closes within the domain.
        observed = max(0, min(1000000, observed + rng.choice([-12, 0, 9])))
        events.append(entry(sku, 'CLOSE', observed))
        pending.append(events)
    result = []
    while pending:
        i = rng.randrange(len(pending))
        result.append(pending[i].pop(0))
        if not pending[i]:
            pending.pop(i)
    return result


def invoke(command, data):
    return subprocess.run(command, input=data, capture_output=True, timeout=30,
                          env=dict(os.environ, NODE_NO_WARNINGS='1'))


def check_good(commands, data, records):
    expected = oracle(records)
    for command in commands:
        r = invoke(command, data)
        if (r.returncode, r.stdout, r.stderr) != (0, expected, b''):
            raise AssertionError(('valid case', command, r.returncode, r.stdout[:300], r.stderr, expected[:300]))


def check_bad(commands, data, code, record):
    expected = f'INVENTORY-RECON-E{code} record {record}\n'.encode()
    for command in commands:
        r = invoke(command, data)
        if (r.returncode, r.stdout, r.stderr) != (2, b'', expected):
            raise AssertionError(('invalid case', command, data[:200], r.returncode, r.stdout[:200], r.stderr, expected))


def main():
    if len(sys.argv) not in (2, 4):
        raise SystemExit('usage: test-oracle.py NATIVE [WASI_RUNNER WASM]')
    commands = [[sys.argv[1]]]
    if len(sys.argv) == 4:
        commands.append(sys.argv[2:])
    backends = 'native/WASI' if len(commands) == 2 else 'native'
    here = pathlib.Path(__file__).parent
    sample = (here/'sample.json').read_bytes()
    sample_records = json.loads(sample)['records']
    assert oracle(sample_records) == (here/'expected.json').read_bytes()
    check_good(commands, sample, sample_records)
    # Stable grouping changes interleaving but preserves each SKU's event order.
    check_good(commands, encode(sorted(sample_records,key=lambda r:r['sku'])), sample_records)
    good = [[], [entry(1,'OPEN',0),entry(1,'CLOSE',0)],
            [entry(2147483647,'OPEN',1000000),entry(2147483647,'RECEIVE',1000000),entry(2147483647,'SALE',1000000),entry(2147483647,'CLOSE',1000000)],
            [entry(1,'OPEN',1000000),entry(1,'RECEIVE',1000000),entry(1,'CLOSE',0)]]
    rng = random.Random(38111)
    for _ in range(16):
        good.append(random_workload(rng,rng.randrange(1,26)))
    maximum = random_workload(rng,256,max_four=True)
    assert len(maximum) == 1024 and len(encode(maximum)) <= 61440
    good.append(maximum)
    # Exact large aggregate: one opening, 1,022 receipts, one closing.
    good.append([entry(1,'OPEN',1000000)]+[entry(1,'RECEIVE',1000000)]*1022+[entry(1,'CLOSE',0)])
    for records in good:
        check_good(commands, encode(records), records)
    # Exactly admitted byte boundary (whitespace after valid JSON) and
    # decoded JSON escape in the event name.
    empty = encode([])
    check_good(commands, empty + b' '*(61440-len(empty)), [])
    escaped = b'{"version":"inventory-reconcile-v1","records":[{"sku":1,"event":"\\u004fPEN","units":0},{"sku":1,"event":"CLOSE","units":0}]}'
    check_good(commands, escaped, good[1])
    bad = [
        (b'',1,0), (b'{',1,0), (b'[]',1,0), (b'{"version":"other","records":[]}',1,0),
        (b'{"version":"inventory-reconcile-v1","version":"inventory-reconcile-v1","records":[]}',1,0),
        (empty + b' '*(61441-len(empty)),2,0),
        (encode([{}]*1025),3,1025), (encode([[]]),4,1),
        (encode([{'sku':1,'event':'OPEN'}]),4,1),
        (encode([entry(0,'OPEN',1)]),5,1), (encode([entry(2147483648,'OPEN',1)]),5,1),
        (encode([entry(1.5,'OPEN',1)]),5,1), (encode([entry('1','OPEN',1)]),5,1),
        (b'{"version":"inventory-reconcile-v1","records":[{"sku":1,"sku":2,"event":"OPEN"}]}',5,1),
        (encode([entry(1,'ADJUST',1)]),6,1),
        (encode([entry(1,'OPEN',-1)]),7,1), (encode([entry(1,'OPEN',1000001)]),7,1),
        (encode([entry(1,'OPEN',0),entry(1,'RECEIVE',0)]),7,2),
        (encode([entry(1,'OPEN',1),entry(1,'SALE',0)]),7,2),
        (encode([entry(1,'OPEN',1),entry(1,'CLOSE',0.5)]),7,2),
        (encode([entry(1,'OPEN',1),entry(1,'OPEN',1)]),8,2),
        (encode([entry(2,'SALE',1)]),9,1), (encode([entry(2,'CLOSE',0)]),9,1),
        (encode([entry(1,'OPEN',1),entry(1,'CLOSE',1),entry(1,'RECEIVE',1)]),10,3),
        (encode([entry(1,'OPEN',1),entry(1,'CLOSE',1),entry(1,'CLOSE',1)]),10,3),
        (encode([entry(1,'OPEN',1),entry(1,'SALE',2)]),11,2),
        (encode([entry(i,'OPEN',0) for i in range(1,258)]),12,257),
        (encode([entry(1,'OPEN',1)]),13,0),
        (encode([entry(1,'OPEN',1),entry(2,'OPEN',2),entry(2,'CLOSE',2)]),13,0),
    ]
    for data,code,record in bad:
        check_bad(commands,data,code,record)
    print(f'PASS: {len(good)+4} exact independent {backends} inventory reports, {len(bad)} exact refusals; maximum workload 256 SKUs / 1,024 records / {len(encode(maximum))} bytes.')

if __name__ == '__main__':
    main()
