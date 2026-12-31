#!/usr/bin/env python3
"""Synthetic local editor protocol QA; no documents, files or network from an editor."""
import json
import os
import subprocess
import sys
from pathlib import Path

URI = 'file:///synthetic-é😀.insi'
BAD = 'fn main(n)\n    // é😀\n    missing(0)\n'
GOOD = 'fn main(n)\n    // é😀\n    0\n'


def raw(value, ascii_only=False):
    return json.dumps(value, ensure_ascii=ascii_only, separators=(',', ':')).encode()


def frame(body):
    return f'Content-Length: {len(body)}\r\n\r\n'.encode() + body


def request(method, params=None, ident=None, ascii_only=False):
    payload = {'jsonrpc': '2.0', 'method': method}
    if params is not None:
        payload['params'] = params
    if ident is not None:
        payload['id'] = ident
    return frame(raw(payload, ascii_only))


def open_doc(text, version):
    return request('textDocument/didOpen', {'textDocument': {
        'uri': URI, 'languageId': 'insilang', 'version': version, 'text': text}})


def change_doc(text, version, uri=URI, ascii_only=False):
    return request('textDocument/didChange', {'textDocument': {'uri': uri, 'version': version},
        'contentChanges': [{'text': text}]}, ascii_only=ascii_only)


def initialization(encodings):
    return request('initialize', {'capabilities': {'general': {'positionEncodings': encodings}}}, 17)


def invoke(command, data):
    return subprocess.run(command, input=data, capture_output=True, timeout=30,
                          env=dict(os.environ, NODE_NO_WARNINGS='1'))


def success(command, data):
    r = invoke(command, data)
    if r.returncode != 0 or r.stderr:
        raise AssertionError((r.returncode, r.stdout, r.stderr))
    return r.stdout


def refusal(command, data):
    r = invoke(command, data)
    if r.returncode != 2 or r.stdout or not r.stderr:
        raise AssertionError((r.returncode, r.stdout, r.stderr))


def records(data):
    result = []
    while data:
        header, body = data.split(b'\r\n\r\n', 1)
        length = int(header.removeprefix(b'Content-Length: '))
        if header != f'Content-Length: {length}'.encode() or len(body) < length:
            raise AssertionError('Bad response framing')
        result.append(json.loads(body[:length]))
        data = body[length:]
    return result


def main():
    if len(sys.argv) not in (4, 5):
        raise SystemExit('usage: test-lifecycle.py COMPILER REQUEST DIAGNOSTIC [WASI_RUNNER]')
    compiler, req, diag = sys.argv[1:4]
    runner = sys.argv[4:] if len(sys.argv) == 5 else []
    compile_cmd, request_cmd, diag_cmd = runner+[compiler], runner+[req], runner+[diag]
    init_resp = {'jsonrpc': '2.0', 'id': 17, 'result': {'capabilities': {
        'positionEncoding': 'utf-16', 'textDocumentSync': {'openClose': True, 'change': 1}}}}
    init = initialization(['utf-8', 'utf-16'])
    def state(message, phase=1, version_plus_one=0, uri=b''):
        return f'{phase}\n{version_plus_one}\n'.encode() + uri+b'\n'+message
    assert success(request_cmd,state(init,0)) == b'ready\n'+raw(init_resp)
    unsupported = success(request_cmd,state(initialization(['utf-8']),0))
    assert unsupported.startswith(b'reply\n') and json.loads(unsupported.split(b'\n',1)[1])['error']['code'] == -32602
    duplicate=frame(b'{"jsonrpc":"2.0","id":17,"method":"initialize","params":{"capabilities":{"general":{"positionEncodings":["utf-8"],"positionEncodings":["utf-16"]}}}}')
    refused=success(request_cmd,state(duplicate,0))
    assert refused.startswith(b'reply\n') and json.loads(refused.split(b'\n',1)[1])['error']['code'] == -32602
    uri_token = raw(URI)
    check = success(request_cmd,state(open_doc(BAD,1)))
    assert check == b'check\n1\n'+uri_token+b'\n'+BAD.encode()
    # Differently escaped representations of the same URI and source match.
    correction = success(request_cmd,state(change_doc(GOOD,2,ascii_only=True),1,2,uri_token))
    assert correction == b'check\n2\n'+raw(URI,True)+b'\n'+GOOD.encode()
    for stale in (0,1,2):
        assert success(request_cmd,state(change_doc(BAD,stale),1,3,uri_token)) == b'noop\n'
    assert success(request_cmd,state(change_doc(BAD,9,'file:///other.insi'),1,3,uri_token)) == b'noop\n'
    assert success(request_cmd,state(open_doc(BAD,9),1,3,uri_token)) == b'noop\n'
    close = request('textDocument/didClose',{'textDocument':{'uri':URI}},ascii_only=True)
    clear = {'jsonrpc':'2.0','method':'textDocument/publishDiagnostics','params':{'uri':URI,'diagnostics':[]}}
    assert success(request_cmd,state(close,1,3,uri_token)) == b'close\n'+raw(clear)
    shutdown = request('shutdown',ident='done')
    assert success(request_cmd,state(shutdown,1,3,uri_token)) == b'shutdown\n'+raw({'jsonrpc':'2.0','id':'done','result':None})
    assert success(request_cmd,state(request('exit'),2)) == b'exit\n'
    refusal(request_cmd,state(init[:-1],0))
    refusal(request_cmd,state(init+init,0))
    refusal(request_cmd,state(frame(b'{"jsonrpc":"2.0","method":"x","method":"exit"}'),2))
    refusal(request_cmd,state(request('textDocument/didChange',{'textDocument':{'uri':URI,'version':3},'contentChanges':[{'range':{},'text':GOOD}]}),1,3,uri_token))
    refusal(request_cmd,state(open_doc('x'*32769,1)))
    # Independently obtain real compiler status/stderr from source bytes.
    bad = invoke(compile_cmd,BAD.encode())
    assert (bad.returncode,bad.stdout,bad.stderr) == (2,b'',b'Insi E6 at byte 29: unknown name\n')
    good = invoke(compile_cmd,GOOD.encode())
    assert good.returncode == 0 and good.stdout and not good.stderr
    def diagnostic(text,version,status,stderr):
        source=text.encode()
        return f'{version}\n'.encode()+uri_token+f'\n{status}\n{len(source)}\n'.encode()+source+stderr
    # The expected position derives from the actual compiler cursor, independently.
    prefix=BAD.encode()[:29].decode()
    line=prefix.count('\n'); column=len(prefix.rsplit('\n',1)[-1].encode('utf-16-le'))//2
    assert (line,column)==(2,4)
    pos={'line':line,'character':column}
    err={'jsonrpc':'2.0','method':'textDocument/publishDiagnostics','params':{'uri':URI,'version':1,
        'diagnostics':[{'range':{'start':pos,'end':pos},'severity':1,'code':6,'source':'InsiLang','message':'unknown name'}]}}
    fixed={'jsonrpc':'2.0','method':'textDocument/publishDiagnostics','params':{'uri':URI,'version':2,'diagnostics':[]}}
    assert success(diag_cmd,diagnostic(BAD,1,bad.returncode,bad.stderr))==raw(err)
    assert success(diag_cmd,diagnostic(GOOD,2,good.returncode,good.stderr))==raw(fixed)
    refusal(diag_cmd,diagnostic(BAD,1,2,b''))
    refusal(diag_cmd,diagnostic(BAD,1,2,b'Insi E6 at byte 19: unknown name\n'))  # UTF-8 interior
    refusal(diag_cmd,diagnostic(BAD,1,2,b'Insi E6 at byte 99999: unknown name\n'))
    refusal(diag_cmd,diagnostic(GOOD,2,0,b'unexpected\n'))
    print('PASS: exact request/diagnostic worker lifecycle, Unicode URI and versions, bounded malformed refusal, real compiler correction.')
    if not runner:
        host = str(Path(__file__).with_name('insi-editor'))
        command=[host,compiler]
        sequence=b''.join([init,request('initialized',{}),open_doc(BAD,1),change_doc(GOOD,2,ascii_only=True),
                           change_doc(BAD,1),change_doc(BAD,2),close,shutdown,request('exit')])
        actual=records(success(command,sequence))
        assert actual == [init_resp,err,fixed,clear,{'jsonrpc':'2.0','id':'done','result':None}]
        # Invalid header or body cannot produce a partial response.
        refusal(command,b'Content-Len\0gth: 2\r\n\r\n{}')
        refusal(command,b'Content-Length: 99999\r\n\r\n')
        refusal(command,b'Content-Length: 3\r\n\r\n{}')
        refusal(command,b'Content-Length: 2\r\nContent-Length: 2\r\n\r\n{}')
        refusal(command,b'Content-Length: 3\r\n\r\n{\0}')
        print('PASS: real native stdio session with byte-counted responses, stale-version suppression and close clearing.')

if __name__ == '__main__':
    main()
