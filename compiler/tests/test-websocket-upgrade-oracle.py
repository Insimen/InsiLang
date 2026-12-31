#!/usr/bin/env python3
"""Independent regex/bytes/Base64/SHA1 oracle for the deliberately strict HTTP subset."""
import base64
import hashlib
import random
import re
import sys
sys.dont_write_bytecode = True
from wasi_batch import invoke_cases, oracle_command

GUID = b"258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
KEY = b"dGhlIHNhbXBsZSBub25jZQ=="
TOKEN = rb"[!#$%&'*+.^_`|~0-9A-Za-z-]+"
LABEL = rb"[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?"
AUTH = re.compile(rb"(?:" + LABEL + rb"\.)*" + LABEL + rb"(?::[0-9]{1,19})?")

def authority(value):
    if not AUTH.fullmatch(value):
        return False
    host, _, port = value.partition(b":")
    return len(host) <= 253 and (not port or 0 < int(port) <= 65535)

def tokens(value, fold=False):
    values = [item.strip(b" \t") for item in value.split(b",")]
    if len(values) > 16 or not all(re.fullmatch(TOKEN, x) for x in values):
        return None
    if fold:
        values = [item.lower() for item in values]
    return values if len(set(values)) == len(values) else None

def oracle(request, policy):
    target, host, origin, protocol = policy
    if len(request) > 8192 or not request.endswith(b"\r\n\r\n"):
        return None
    lines = request[:-4].split(b"\r\n")
    if not lines or lines[0] != b"GET " + target + b" HTTP/1.1" or len(lines)-1 > 64:
        return None
    headers = {}
    for line in lines[1:]:
        name, sep, value = line.partition(b":")
        name = name.lower()
        if not sep or not re.fullmatch(TOKEN, name) or name in headers or not re.fullmatch(rb"[\t\x20-\x7e]*", value):
            return None
        headers[name] = value.strip(b" \t")
    if any(k in headers for k in (b"transfer-encoding", b"expect", b"sec-websocket-extensions", b"sec-websocket-accept")):
        return None
    h = headers.get(b"host", b"")
    if not authority(h) or h.lower() != host.lower():
        return None
    c = tokens(headers.get(b"connection", b""), True)
    if not c or b"upgrade" not in c or b"close" in c:
        return None
    if headers.get(b"upgrade", b"").lower() != b"websocket" or headers.get(b"sec-websocket-version") != b"13":
        return None
    o = headers.get(b"origin")
    if o != (origin or None):
        return None
    if origin:
        scheme, sep, origin_host = origin.partition(b"://")
        if not sep or scheme not in (b"http", b"https") or not authority(origin_host):
            return None
    p = headers.get(b"sec-websocket-protocol")
    if protocol:
        if p is None or protocol not in (tokens(p) or []):
            return None
    elif p is not None:
        return None
    l = headers.get(b"content-length")
    if l is not None and not re.fullmatch(rb"0{1,19}", l):
        return None
    key = headers.get(b"sec-websocket-key", b"")
    try:
        raw = base64.b64decode(key, validate=True)
    except (ValueError, base64.binascii.Error):
        return None
    if len(raw) != 16 or base64.b64encode(raw) != key:
        return None
    return base64.b64encode(hashlib.sha1(key + GUID).digest())

POLICIES = [(b"/chat?room=1", b"server.example.com", b"https://example.com", b"chat"), (b"/", b"localhost:8080", b"", b"")]
def fields(policy, key=KEY):
    target, host, origin, protocol = policy
    result = [b"Host: " + host, b"Upgrade: websocket", b"Connection: Upgrade", b"Sec-WebSocket-Key: " + key, b"Sec-WebSocket-Version: 13"]
    if origin:
        result += [b"Origin: " + origin, b"Sec-WebSocket-Protocol: " + protocol]
    return result

def request(policy, headers, line=None):
    return (line or (b"GET " + policy[0] + b" HTTP/1.1")) + b"\r\n" + b"\r\n".join(headers) + b"\r\n\r\n"

def cases(policy, full):
    base = fields(policy)
    canonical = request(policy, base)
    yield canonical
    rng = random.Random(6455)
    for _ in range(30 if full else 8):
        h = fields(policy, base64.b64encode(rng.randbytes(16)))
        rng.shuffle(h)
        yield request(policy, h)
    yield request(policy, [x.lower() if i not in (3,) else x for i, x in enumerate(base)])
    yield request(policy, [b"host:\t " + policy[1].upper() + b" \t", b"uPgRaDe: WebSocket", b"Connection: keep-alive , \t UpGrAdE", *base[3:]])
    yield request(policy, base + [b"Content-Length: 000", b"X-Trace: ok\tvalue"])
    for i in range(len(base)):
        yield request(policy, base[:i] + base[i+1:])
        yield request(policy, base + [base[i].lower()])
        name = base[i].split(b":")[0]
        for value in (b"", b"\x00", b"\x7f", b"\xff", b"\r\n injected", b"\nvalue"):
            yield request(policy, base[:i] + [name + b": " + value] + base[i+1:])
    for changed in (b"Connection: close, upgrade", b"Connection: upgrade,", b"Connection: ,upgrade", b"Connection: upgrade,,x", b"Connection: upgrade, Upgrade", b"Connection: upgr ade", b"Connection: Upgrade\t", b"Connection: upgrade, " + b", ".join(b"x%d" % i for i in range(15)), b"Connection: upgrade, " + b", ".join(b"x%d" % i for i in range(16))):
        yield request(policy, base[:2] + [changed] + base[3:])
    for changed in (b"Upgrade: websocket, h2c", b"Upgrade: websocket/13", b"Upgrade: h2c", b"Sec-WebSocket-Version: 12", b"Sec-WebSocket-Version: 013", b"Sec-WebSocket-Version: 13, 12"):
        index = 1 if changed.startswith(b"Upgrade") else 4
        yield request(policy, base[:index] + [changed] + base[index+1:])
    for x in (b"Transfer-Encoding: chunked", b"Expect: 100-continue", b"Sec-WebSocket-Extensions: permessage-deflate", b"Sec-WebSocket-Accept: fake", b"Content-Length: 1", b"Content-Length: 0\r\nContent-Length: 0", b" Content-Length: 0", b"X: one\r\nx: two", b"Invalid Name: x", b"A : value", b"X: value\r\n\tcontinued"):
        yield request(policy, base+[x])
    for line in (b"POST " + policy[0] + b" HTTP/1.1", b"get " + policy[0] + b" HTTP/1.1", b"GET " + policy[0] + b" HTTP/1.0", b"GET " + policy[0] + b" HTTP/2", b"GET /other HTTP/1.1", b"GET  " + policy[0] + b" HTTP/1.1"):
        yield request(policy, base, line)
    if policy[2]:
        for x in (b"Origin: null", b"Origin: https://example.com/", b"Origin: https://evil.example", b"Origin: https://example.com:443"):
            yield request(policy, base[:5]+[x]+base[6:])
        for x in (b"Sec-WebSocket-Protocol: other, chat", b"Sec-WebSocket-Protocol: chat, other", b"Sec-WebSocket-Protocol: Chat", b"Sec-WebSocket-Protocol: chat, chat", b"Sec-WebSocket-Protocol: chat, Chat", b"Sec-WebSocket-Protocol: chat,", b"Sec-WebSocket-Protocol: chat, invalid/token"):
            yield request(policy, base[:6]+[x])
    else:
        yield request(policy, base+[b"Origin: https://example.com"])
        yield request(policy, base+[b"Sec-WebSocket-Protocol: chat"])
    for key in (KEY[:-3]+b"R==", KEY[:-1], b"A"*24, b" "*24, KEY.replace(b"+", b"/"), KEY[:5]+b"_"+KEY[6:]):
        yield request(policy, fields(policy, key))
    yield canonical+b"\x81\x00"
    yield canonical+canonical
    yield canonical.replace(b"\r\n", b"\n")
    yield canonical.replace(b"\r\n", b"\r")
    for stop in range(len(canonical)) if full else (0, 1, 4, len(canonical)-3, len(canonical)-1):
        yield canonical[:stop]
    extras = 64-len(base)
    for count in (extras, extras+1):
        yield request(policy, base+[b"X-%d: y" % i for i in range(count)])
    for size in (8191, 8192, 8193):
        overhead=len(request(policy,base+[b"X-Large: "]))
        yield request(policy, base+[b"X-Large: "+b"x"*(size-overhead)])

def main():
    command, in_process = oracle_command(sys.argv[1:])
    if len(command) < 2:
        raise SystemExit("Supply both local upgrade drivers and optional runner arguments.")
    runner = command[:-2]
    drivers = command[-2:]
    good=bad=checked=0
    for index,(policy,driver) in enumerate(zip(POLICIES,drivers)):
        requests = list(dict.fromkeys(cases(policy,index==0)))
        actual = invoke_cases(runner+[driver], requests, in_process=in_process)
        count=0
        for label,(req,result) in enumerate(zip(requests,actual)):
            expected=oracle(req,policy)
            if expected is None:
                if (result.returncode,result.stdout,result.stderr) != (2,b"",b"Invalid WebSocket upgrade.\n"):
                    raise AssertionError((index,label,req,result))
                bad+=1
            else:
                if (result.returncode,result.stdout,result.stderr) != (0,expected,b""):
                    raise AssertionError((index,label,req,result,expected))
                good+=1
            count+=1
        if count != len(requests):
            raise AssertionError(("Incomplete upgrade policy oracle.",index,count,len(requests)))
        checked+=count
    if (good,bad,checked) != (59,420,479):
        raise AssertionError(("Unexpected upgrade corpus totals.",good,bad,checked))
    print(f"PASS: {good} exact opening accept values and {bad} fail-closed request refusals.")

if __name__=="__main__":
    main()
