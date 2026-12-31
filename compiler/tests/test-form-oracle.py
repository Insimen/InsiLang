#!/usr/bin/env python3
"""Independent Unicode, integer and presence-status oracle. Synthetic inputs only."""
import random, re, subprocess, sys
CMD=sys.argv[1:]
MIN=-(1<<63); MAX=(1<<63)-1

def oracle(mode,present,required,lower,upper,slot,value):
    if mode==3: lower,upper=0,4096
    if mode in (2,4):
        lower=MIN if lower==255 else lower-128
        upper=MAX if upper==255 else upper-128
        rule_bad=lower>upper or slot==255 or mode==4
    else:
        rule_bad=lower>(upper) or (mode==0 and (lower<1 or upper>128))
    if rule_bad or present not in (0,1) or required not in (0,1) or (present==0 and value):return (3,707)
    if not present:return (1+required,707)
    if mode==0:
        status=4 if len(value)<lower else 5 if len(value)>upper else 0 if re.fullmatch(rb'[A-Za-z_][A-Za-z0-9_]*',value) else 6
        return status,707
    if mode in (1,3):
        if len(value)>16384:return 5,707
        try: text=value.decode('utf-8','strict')
        except UnicodeError:return 6,707
        if any(ord(c)<32 or ord(c)==127 for c in text):return 6,707
        return (4 if len(text)<lower else 5 if len(text)>upper else 0),707
    if not value:return 4,707
    if len(value)>20:return 5,707
    if not re.fullmatch(rb'-?[0-9]+',value):return 6,707
    digits=value[1:] if value.startswith(b'-') else value
    number=int(value)
    if len(digits)>19 or not MIN<=number<=MAX or not lower<=number<=upper:return 7,707
    return 0,number

def verify(mode,value,present=1,required=1,lower=1,upper=128,slot=0):
    if isinstance(value,str):value=value.encode()
    expected=oracle(mode,present,required,lower,upper,slot,value)
    request=bytes([mode,present,required,lower,upper,slot,0,0])+value
    r=subprocess.run(CMD,input=request,capture_output=True,timeout=10)
    assert (r.returncode,r.stdout,r.stderr)==(0,f'{expected[0]},{expected[1]}\n'.encode(),b''),(mode,value[:40],expected,r)

for value in ('a','A0','_','abc_093','1x','a-b','é','😀','a b','a\x00','', 'x'*128,'x'*129):verify(0,value)
for value in ('','a','é','e\u0301','😀','a😀é','นาย','\x00','\n','\x7f',b'\xc0\x80',b'\xed\xa0\x80',b'\xf0\x9f',b'\xff'):
    verify(1,value,lower=0,upper=3)
for value in ('😀'*4096,'😀'*4097,'a'*4096,'a'*4097): verify(3,value)
for value in ('0','-0','0002','-0002','1','-1',str(MIN),str(MAX),str(MIN-1),str(MAX+1),'99999999999999999999','-99999999999999999999','1.0','+1','1e0','-','--1',' 1','',b'\x00','-0000000000000000000'):
    verify(2,value,lower=255,upper=255)
for value in ('-4','-3','0','3','4'):verify(2,value,lower=125,upper=131)
for mode in (0,1,2):
    lower,upper=(255,255) if mode==2 else (1,20)
    for present,req,value in [(0,0,b''),(0,1,b''),(0,0,b'a'),(2,1,b''),(1,2,b''),(1,0,b'')]:verify(mode,value,present,req,lower,upper)
verify(0,'a',lower=0);verify(0,'a',upper=129);verify(0,'a',lower=3,upper=2)
verify(1,'a',lower=3,upper=2);verify(2,'0',lower=130,upper=129)
verify(2,'0',lower=255,upper=255,slot=255);verify(4,'0',lower=255,upper=255)
verify(2,str(MIN),lower=255,upper=255,slot=254);verify(2,'oops',lower=255,upper=255,slot=254)
rng=random.Random(2027)
for _ in range(16):
    x=rng.randrange(MIN,MAX+1);verify(2,str(x),lower=255,upper=255)
print('PASS: form presence, identifier and Unicode scalar bounds, signed integer extrema and interval, caller slot preserved on refusals.')
