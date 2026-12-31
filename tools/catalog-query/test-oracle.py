#!/usr/bin/env python3
"""Independent reference for a synthetic offline catalog; no external data."""
import json
import os
import pathlib
import random
import subprocess
import sys

VERSION = 'catalog-query-v1'
DEFAULT = {'kind':'all','availability':'any','min_price':0,'max_price':1000000000,
           'sort':'id_asc','page':1,'page_size':20}


def item(id,kind,title,price,available):
    return {'id':id,'kind':kind,'title':title,'price_minor':price,'available':available}


def query(**changes):
    return dict(DEFAULT,**changes)


def data(items,criteria):
    return {'version':VERSION,'items':items,'query':criteria}


def encode(value, ascii_only=False):
    return json.dumps(value,ensure_ascii=ascii_only,separators=(',',':')).encode()


def oracle(doc):
    criteria=doc['query']
    matches=[]
    for r in doc['items']:
        if criteria['kind']!='all' and criteria['kind']!=r['kind']:
            continue
        if criteria['availability']=='available' and not r['available']:
            continue
        if criteria['availability']=='unavailable' and r['available']:
            continue
        if not criteria['min_price']<=r['price_minor']<=criteria['max_price']:
            continue
        matches.append(item(r['id'],r['kind'],r['title'],r['price_minor'],r['available']))
    sort=criteria['sort']
    if sort=='id_asc':
        matches.sort(key=lambda r:r['id'])
    elif sort=='price_asc':
        matches.sort(key=lambda r:(r['price_minor'],r['id']))
    else:
        matches.sort(key=lambda r:(-r['price_minor'],r['id']))
    total=len(matches)
    page,size=criteria['page'],criteria['page_size']
    selected=matches[(page-1)*size:page*size]
    return encode({'version':VERSION,'total':total,'page':page,'page_size':size,
                   'pages':(total+size-1)//size,'count':len(selected),'items':selected})+b'\n'


def invoke(command, payload):
    return subprocess.run(command,input=payload,capture_output=True,timeout=30,
                          env=dict(os.environ,NODE_NO_WARNINGS='1'))


def good(commands, payload, doc):
    expected=oracle(doc)
    for command in commands:
        r=invoke(command,payload)
        if (r.returncode,r.stdout,r.stderr)!=(0,expected,b''):
            raise AssertionError(('valid case',command,r.returncode,r.stdout[:300],r.stderr,expected[:300]))


def bad(commands,payload,code,index):
    expected=f'CATALOG-E{code} item {index}\n'.encode()
    for command in commands:
        r=invoke(command,payload)
        if (r.returncode,r.stdout,r.stderr)!=(2,b'',expected):
            raise AssertionError(('invalid case',command,payload[:200],r.returncode,r.stdout[:200],r.stderr,expected))


def main():
    if len(sys.argv) not in (2, 4):
        raise SystemExit('usage: test-oracle.py NATIVE [WASI_RUNNER WASM]')
    commands=[[sys.argv[1]]]
    if len(sys.argv) == 4:
        commands.append(sys.argv[2:])
    backends = 'native/WASI' if len(commands) == 2 else 'native'
    here=pathlib.Path(__file__).parent
    sample=(here/'sample.json').read_bytes()
    sample_doc=json.loads(sample)
    assert oracle(sample_doc)==(here/'expected.json').read_bytes()
    good(commands,sample,sample_doc)
    cases=[data([],query()),data([],query(page=1000000,page_size=100)),
           data(sample_doc['items'],query(**{k:v for k,v in sample_doc['query'].items() if k!='page'},page=2)),
           data(sample_doc['items'],query(**{k:v for k,v in sample_doc['query'].items() if k!='page'},page=3))]
    special=[item(2147483647,'service','Café 😀 "quoted" \\',1000000000,True),
             item(1,'product','Zero',0,False),item(42,'service','Equal',1000000000,True),
             item(9,'product','Bound',0,True)]
    for sort in ('id_asc','price_asc','price_desc'):
        for availability in ('any','available','unavailable'):
            cases.append(data(special,query(sort=sort,availability=availability,page_size=1,page=2)))
        cases.append(data(special,query(sort=sort,min_price=1000000000,max_price=1000000000)))
    cases.append(data(special,query(kind='product',min_price=0,max_price=0)))
    # Literal vs escaped Unicode, reordered input, and id tie order are exact.
    canon=data(special,query(sort='price_desc'))
    good(commands,encode(canon),canon)
    good(commands,encode(canon,True),canon)
    good(commands,encode(data(list(reversed(special)),canon['query'])),canon)
    rng=random.Random(80311)
    for _ in range(14):
        count=rng.randrange(1,75)
        ids=rng.sample(range(1,2147483648),count)
        rows=[item(id,rng.choice(['service','product']),f'Item {j} é',rng.randrange(0,1000000001),rng.choice([True,False])) for j,id in enumerate(ids)]
        low,high=sorted((rng.randrange(0,1000000001),rng.randrange(0,1000000001)))
        cases.append(data(rows,query(kind=rng.choice(['all','service','product']),availability=rng.choice(['any','available','unavailable']),
                                    min_price=low,max_price=high,sort=rng.choice(['id_asc','price_asc','price_desc']),page=rng.randrange(1,5),page_size=rng.randrange(1,20))))
    ids=rng.sample(range(1,2147483648),512)
    maximum=[item(id,'service' if j%2 else 'product',f'Synthetic {j}',(j%23)*100000, j%3!=0) for j,id in enumerate(ids)]
    for sort in ('id_asc','price_asc','price_desc'):
        for page in (1,6,7):
            cases.append(data(maximum,query(sort=sort,page=page,page_size=100)))
    assert len(encode(cases[-1]))<=61440
    cases.append(data([item(1,'service','x'*256,0,True)],query()))
    for doc in cases:
        good(commands,encode(doc),doc)
    empty=data([],query())
    exact=encode(empty)
    good(commands,exact+b' '*(61440-len(exact)),empty)
    # Invalid contracts are precise and never emit a partial JSON report.
    ordinary=[item(1,'service','Synthetic',10,True)]
    invalid=[(b'',1,0),(b'{',1,0),(b'[]',1,0),
             (encode({'version':'wrong','items':[],'query':query()}),1,0),
             (encode({'version':VERSION,'items':[]}),1,0),
             (exact+b' '*(61441-len(exact)),2,0),
             (encode(data([],{k:v for k,v in query().items() if k!='sort'})),3,0),
             (encode(data([],query(extra=1))),3,0),
             (encode(data([],query(kind='unknown'))),4,0),
             (encode(data([],query(availability='yes'))),4,0),
             (encode(data([],query(sort='title'))),4,0),
             (encode(data([],query(min_price=10,max_price=9))),4,0),
             (encode(data([],query(min_price=-1))),4,0),
             (encode(data([],query(max_price=1000000001))),4,0),
             (encode(data([],query(page=0))),4,0),
             (encode(data([],query(page=1000001))),4,0),
             (encode(data([],query(page_size=0))),4,0),
             (encode(data([],query(page_size=101))),4,0),
             (encode(data([],query(page=1.5))),4,0),
             (encode(data([[]],query())),5,1),
             (encode(data([{'id':1,'kind':'service'}],query())),5,1),
             (encode(data([item(0,'service','X',0,True)],query())),6,1),
             (encode(data([item(2147483648,'service','X',0,True)],query())),6,1),
             (encode(data([item('1','service','X',0,True)],query())),6,1),
             (encode(data([item(1,'all','X',0,True)],query())),7,1),
             (encode(data([item(1,'service','',0,True)],query())),7,1),
             (encode(data([item(1,'service','x'*257,0,True)],query())),7,1),
             (encode(data([item(1,'service','Line\nfeed',0,True)],query())),7,1),
             (encode(data([item(1,'service','Control\x7f',0,True)],query())),7,1),
             (encode(data([item(1,'service','Control\x85',0,True)],query())),7,1),
             (encode(data([item(1,'service','X',-1,True)],query())),8,1),
             (encode(data([item(1,'service','X',1000000001,True)],query())),8,1),
             (encode(data([item(1,'service','X',0.5,True)],query())),8,1),
             (encode(data([item(1,'service','X',0,1)],query())),9,1),
             (encode(data([item(1,'service','X',0,'true')],query())),9,1),
             (encode(data(ordinary+ordinary,query(kind='product'))),10,2),
             (encode(data([{}]*513,query())),12,513)]
    # Missing/ambiguous identifier must be rejected, not silently selected.
    duplicated=encode(data(ordinary,query())).replace(b'"id":1,',b'"id":1,"id":2,').replace(b',"available":true',b'')
    invalid.append((duplicated,6,1))
    for payload,code,index in invalid:
        bad(commands,payload,code,index)
    print(f'PASS: {len(cases)+5} exact independent {backends} catalog responses, {len(invalid)} exact refusals; full 512-item workload {len(encode(data(maximum,query())))} bytes.')

if __name__=='__main__':
    main()
