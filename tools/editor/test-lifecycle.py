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
SHORT = 'fn main(n)\n    0\n'
TYPES = 'enum Shade\n    Red\nstruct Point\n    x: int\nfn main(n)\n    0 // é😀\n'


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


def symbol_request(uri=URI, ident=29, ascii_only=False):
    return request('textDocument/documentSymbol', {'textDocument': {'uri': uri}},
                   ident, ascii_only)


def folding_request(uri=URI, ident=39, ascii_only=False):
    return request('textDocument/foldingRange', {'textDocument': {'uri': uri}},
                   ident, ascii_only)


def hover_request(line, col, uri=URI, ident=49, ascii_only=False):
    return request('textDocument/hover', {'textDocument': {'uri': uri},
                   'position': position(line,col)},ident,ascii_only)


def hover_result(ident, text, line, start, end):
    return {'jsonrpc':'2.0','id':ident,'result':{'contents':{'kind':'plaintext','value':text},
            'range':{'start':position(line,start),'end':position(line,end)}}}


def completion_request(line,col,uri=URI,ident=59,context=None,ascii_only=False):
    params={'textDocument':{'uri':uri},'position':position(line,col)}
    if context is not None: params['context']=context
    return request('textDocument/completion',params,ident,ascii_only)


def completion_item(name,kind,line,start,end):
    return {'label':name,'kind':kind,'textEdit':{'range':{'start':position(line,start),'end':position(line,end)},'newText':name}}


def fold(first, last):
    return {'startLine': first, 'endLine': last}


def position(line, column):
    return {'line': line, 'character': column}


def symbol(name, kind, first, name_column, last, last_text):
    return {'name': name, 'kind': kind,
            'range': {'start': position(first, 0),
                      'end': position(last, len(last_text.encode('utf-16-le'))//2)},
            'selectionRange': {'start': position(first, name_column),
                               'end': position(first, name_column+len(name))}}


def symbol_result(ident, symbols):
    return {'jsonrpc': '2.0', 'id': ident, 'result': symbols}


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
    if len(sys.argv) not in (5, 6):
        raise SystemExit('usage: test-lifecycle.py COMPILER REQUEST DIAGNOSTIC SYMBOLS [WASI_RUNNER]')
    compiler, req, diag, symbols = sys.argv[1:5]
    runner = sys.argv[5:] if len(sys.argv) == 6 else []
    compile_cmd, request_cmd, diag_cmd, symbol_cmd = runner+[compiler], runner+[req], runner+[diag], runner+[symbols]
    init_resp = {'jsonrpc': '2.0', 'id': 17, 'result': {'capabilities': {
        'positionEncoding': 'utf-16', 'textDocumentSync': {'openClose': True, 'change': 1},
        'documentSymbolProvider': True, 'foldingRangeProvider': True, 'hoverProvider': True, 'completionProvider': {}}}}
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
    # Request routing consumes only the already-open URI and preserves the
    # exact request ID, including JSON escapes. Other URI or phase cannot
    # access retained text, even if the URI looks like a real local path.
    ident = 'outline-é😀\n'
    query = symbol_request(URI, ident, ascii_only=True)
    assert success(request_cmd,state(query,1,3,uri_token)) == b'symbols\n'+raw(ident,True)+b'\n'
    assert success(request_cmd,state(query,1,3,raw(URI,True))) == b'symbols\n'+raw(ident,True)+b'\n'
    for message, phase, old, code in (
        (query,1,b'',-32602), (symbol_request('file:///etc/passwd'),1,uri_token,-32602),
        (query,0,uri_token,-32601), (query,2,uri_token,-32601),
        (request('textDocument/documentSymbol',{},29),1,uri_token,-32602),
        (frame(b'{"jsonrpc":"2.0","method":"textDocument/documentSymbol","id":29,"params":{"textDocument":{"uri":"a","uri":"b"}}}'),1,uri_token,-32602),
    ):
        result = success(request_cmd,state(message,phase,3,old))
        assert result.startswith(b'reply\n') and json.loads(result.split(b'\n',1)[1])['error']['code']==code

    # Folding uses the identical URI admission and escaped ID handling.
    # Line-only ranges also satisfy a client explicitly preferring them.
    folding_init=request('initialize',{'capabilities':{'textDocument':{
        'foldingRange':{'lineFoldingOnly':True,'rangeLimit':1}}}},17)
    assert success(request_cmd,state(folding_init,0)) == b'ready\n'+raw(init_resp)
    folding_id='fold-é😀\n'
    fold_query=folding_request(URI,folding_id,ascii_only=True)
    assert success(request_cmd,state(fold_query,1,3,uri_token))==b'folding\n'+raw(folding_id,True)+b'\n'
    assert success(request_cmd,state(fold_query,1,3,raw(URI,True)))==b'folding\n'+raw(folding_id,True)+b'\n'
    for message, phase, old, code in (
        (fold_query,1,b'',-32602), (folding_request('file:///etc/passwd'),1,uri_token,-32602),
        (fold_query,0,uri_token,-32601), (fold_query,2,uri_token,-32601),
        (request('textDocument/foldingRange',{},39),1,uri_token,-32602),
        (frame(b'{"jsonrpc":"2.0","method":"textDocument/foldingRange","id":39,"params":{"textDocument":{"uri":"a","uri":"b"}}}'),1,uri_token,-32602),
    ):
        result=success(request_cmd,state(message,phase,3,old))
        assert result.startswith(b'reply\n') and json.loads(result.split(b'\n',1)[1])['error']['code']==code

    hover_id='hover-é😀\n'
    hover_query=hover_request(0,4,ident=hover_id,ascii_only=True)
    assert success(request_cmd,state(hover_query,1,3,uri_token)) == b'hover\n'+raw(hover_id,True)+b'\n0\n4\n'
    for message, phase, old, code in (
        (hover_query,1,b'',-32602), (hover_request(0,4,'file:///not-open.insi'),1,uri_token,-32602),
        (hover_query,0,uri_token,-32601), (hover_query,2,uri_token,-32601),
        (hover_request(-1,4),1,uri_token,-32602), (hover_request(0,32769),1,uri_token,-32602),
        (hover_request(0,4.5),1,uri_token,-32602),
        (frame(b'{"jsonrpc":"2.0","method":"textDocument/hover","id":49,"params":{"textDocument":{"uri":"a"},"position":{"line":0,"line":1}}}'),1,uri_token,-32602),
    ):
        result=success(request_cmd,state(message,phase,3,old))
        assert result.startswith(b'reply\n') and json.loads(result.split(b'\n',1)[1])['error']['code']==code
    completion_id='complete-é😀\n'
    completion_query=completion_request(2,8,ident=completion_id,context={'triggerKind':1},ascii_only=True)
    assert success(request_cmd,state(completion_query,1,3,uri_token))==b'completion\n'+raw(completion_id,True)+b'\n2\n8\n'
    for message,phase,old,code in (
        (completion_query,1,b'',-32602), (completion_request(2,8,'file:///not-open.insi'),1,uri_token,-32602),
        (completion_query,0,uri_token,-32601),(completion_query,2,uri_token,-32601),
        (completion_request(-1,8),1,uri_token,-32602),(completion_request(2,32769),1,uri_token,-32602),
        (completion_request(2,8.5),1,uri_token,-32602),
        (completion_request(2,8,context={'triggerKind':2,'triggerCharacter':'.'}),1,uri_token,-32602),
        (completion_request(2,8,context={'triggerKind':3}),1,uri_token,-32602),
        (frame(b'{"jsonrpc":"2.0","method":"textDocument/completion","id":59,"params":{"textDocument":{"uri":"a"},"position":{"line":0,"character":1},"context":{},"context":{}}}'),1,uri_token,-32602),
    ):
        result=success(request_cmd,state(message,phase,3,old))
        assert result.startswith(b'reply\n') and json.loads(result.split(b'\n',1)[1])['error']['code']==code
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
    def outline(text, ident=29, mode=b'symbols'):
        body=text.encode() if isinstance(text,str) else text
        return json.loads(success(symbol_cmd,mode+b'\n'+raw(ident)+b'\n'+body))

    def folding(text, ident=39):
        return outline(text,ident,b'folding')

    def hover(text,line,col,ident=49):
        body=text.encode() if isinstance(text,str) else text
        return json.loads(success(symbol_cmd,b'hover\n'+raw(ident)+f'\n{line}\n{col}\n'.encode()+body))
    hover_text='// é😀\r\nexport struct Box[T] // comment\r\n    value: T\nfn main(n)\n    0'
    assert hover(hover_text,1,14)==hover_result(49,'export struct Box[T] // comment',1,14,17)
    assert hover(hover_text,3,6)==hover_result(49,'fn main(n)',3,3,7)
    for line,col in ((0,3),(1,17),(2,4),(3,1),(4,4)):
        assert hover(hover_text,line,col)==symbol_result(49,None)
    for line,col in ((0,5),(0,99),(7,0)):
        assert hover(hover_text,line,col)['error']['code']==-32602
    assert hover('enum Shade\n    Red',0,7)==hover_result(49,'enum Shade',0,5,10)
    assert hover('    fn fake(n)\n    0',0,9)==symbol_result(49,None)
    assert hover('fn invalid\n',0,4)==symbol_result(49,None)
    assert hover(b'fn good(n)\n\xff',0,4)['error']['code']==-32602
    long='fn '+(' '*550)+'good(n)'
    assert hover(long,0,553)==hover_result(49,'good',0,553,557)
    refusal(symbol_cmd,b'hover\n49\n32769\n0\nfn main(n)')
    def completion(text,line,col,ident=59):
        body=text.encode() if isinstance(text,str) else text
        return json.loads(success(symbol_cmd,b'completion\n'+raw(ident)+f'\n{line}\n{col}\n'.encode()+body))
    complete_text='// é😀\r\nfn sea(n)\r\n    0\r\nexport enum search[T]\n    Item(T)\nstruct seed\n    x: int\nfn sea(n)\n    0\nfn main(n)\n    se'
    assert completion(complete_text,10,6)==symbol_result(59,[completion_item('sea',3,10,4,6),completion_item('search',13,10,4,6),completion_item('seed',22,10,4,6)])
    complete_unicode='fn sea(n)\n    0\n    😀 se'
    assert completion(complete_unicode,2,9)==symbol_result(59,[completion_item('sea',3,2,7,9)])
    assert completion(complete_unicode,2,5)['error']['code']==-32602
    for suffix,column in [('    Se',6),('    s',4),('    se_more',6),('    sée',5),('    ése',7),('    1se',7),('    // se',9),('    "se',7),('    "x" se',10),('    '+('s'*49),53)]:
        assert completion('fn sea(n)\n    0\n'+suffix,2,column)==symbol_result(59,[]),(suffix,column)
    assert completion(b'fn sea(n)\n\xff',0,4)['error']['code']==-32602
    assert completion('fn sea(n)\n    0',5,0)['error']['code']==-32602
    names=['s'+str(i).zfill(3)+('x'*44) for i in range(180)]
    dense_completion='\n'.join('fn '+name+'(n)' for name in names)+'\n    s'
    largest=success(symbol_cmd,b'completion\n'+raw('x'*1000)+b'\n180\n5\n'+dense_completion.encode())
    assert len(largest)<49152
    assert json.loads(largest)==symbol_result('x'*1000,[completion_item(name,3,180,4,5) for name in names])
    too_many='fn extra(n)\n'+dense_completion
    assert completion(too_many,181,5)['error']['code']==-32602
    # Lexical outline of current module grammar, including exact export and
    # generic declaration forms. Comments, quoted strings, body-local
    # lookalikes and unsupported aliases are not declarations.
    lines = [
        '// fn commented(n)',
        'module demo',
        'export enum  Choice[T,E] // é😀',
        '    Yes(T)',
        '    No(E)',
        '    // trailing comment',
        'export struct Box[T]',
        '    value: T // e\u0301😀',
        'fn plain(n)',
        '    let msg = "fn hidden(n) // enum Fake"',
        '    fn nested(n)',
        '    n // é😀',
        'type Unsupported',
        'fn bad_name( // )',
        'fn bad()',
        'fn if(n)',
        'fn ' + 'a'*49 + '(n)',
        'fn é(n)',
        'fn no_close(n',
        'fn invalid_generic[U](n)',
        'enum Extra junk',
        'struct Empty // header only 😀',
        '    // only a comment',
        'export fn identity[T](value: T) -> T',
        '    value',
        'fn final_name(n) // final 😀',
    ]
    text = '\r\n'.join(lines[:8])+'\r\n'+'\n'.join(lines[8:20])+'\r'+'\n'.join(lines[20:])
    expect = [
        symbol('Choice',10,2,13,4,lines[4]),
        symbol('Box',23,6,14,7,lines[7]),
        symbol('plain',12,8,3,11,lines[11]),
        symbol('Empty',23,21,7,21,lines[21]),
        symbol('identity',12,23,10,24,lines[24]),
        symbol('final_name',12,25,3,25,lines[25]),
    ]
    assert outline(text,ident)==symbol_result(ident,expect)
    # Single-line headers are omitted, no nested or comment/import region
    # folds, and trailing standalone comments are outside the range.
    expected_folds=[fold(2,4),fold(6,7),fold(8,11),fold(23,24)]
    assert folding(text,folding_id)==symbol_result(folding_id,expected_folds)
    assert expected_folds==[fold(x['range']['start']['line'],x['range']['end']['line'])
        for x in expect if x['range']['start']['line']<x['range']['end']['line']]
    assert folding('')==symbol_result(39,[])
    assert folding('// fn hidden(n)\n    "enum Fake"\n')==symbol_result(39,[])
    assert folding('fn lone(n)\n    // comment only\n\n')==symbol_result(39,[])
    assert folding('use a\nuse b\n// a\n// b\n')==symbol_result(39,[])
    assert folding(BAD)==symbol_result(39,[fold(0,2)])
    assert folding(GOOD)==symbol_result(39,[fold(0,2)])
    assert folding(SHORT)==symbol_result(39,[fold(0,1)])
    assert outline('')==symbol_result(29,[])
    assert outline('// fn hidden(n)\n    "enum Fake"\n')==symbol_result(29,[])
    assert outline(BAD)==symbol_result(29,[symbol('main',12,0,3,2,'    missing(0)')])
    assert outline(GOOD)==symbol_result(29,[symbol('main',12,0,3,2,'    0')])
    typed = [symbol('Shade',10,0,5,1,'    Red'),symbol('Point',23,2,7,3,'    x: int'),
             symbol('main',12,4,3,5,'    0 // é😀')]
    assert outline(TYPES)==symbol_result(29,typed)
    typed_folds=[fold(0,1),fold(2,3),fold(4,5)]
    assert folding(TYPES)==symbol_result(39,typed_folds)
    typed_compile=invoke(compile_cmd,TYPES.encode())
    assert typed_compile.returncode==0 and typed_compile.stdout and not typed_compile.stderr
    invalid_utf=outline(b'fn good(n)\n    0\n\xff')
    assert invalid_utf['error']['code']==-32602
    assert folding(b'fn good(n)\n    0\n\xff')['error']['code']==-32602
    for mode in (b'symbols',b'folding'):
        refusal(symbol_cmd,mode+b'\nnull\nfn main(n)\n    0')
        refusal(symbol_cmd,mode+b'\n1\n'+b'x'*32769)
        refusal(symbol_cmd,mode+b'\n1')
    refusal(symbol_cmd,b'unknown\n1\nfn main(n)\n    0')
    # Max-length name, maximal response count and an overflow without a
    # truncated success or partial frame. Output body stays below 49,152.
    names=[f'function_{i:03d}'+'x'*36 for i in range(180)]
    assert all(len(name)==48 for name in names)
    big=''.join(f'fn {name}(n) // 😀\n    0\n' for name in names)
    large_id='x'*1022
    many=success(symbol_cmd,b'symbols\n'+raw(large_id)+b'\n'+big.encode())
    assert len(many)<49152
    expected=[symbol(name,12,i*2,3,i*2+1,'    0') for i,name in enumerate(names)]
    assert json.loads(many)==symbol_result(large_id,expected)
    overflow=outline(big+'fn extra(n)\n    0\n')
    assert overflow['error']['code']==-32602 and 'result' not in overflow
    assert folding(big,large_id)==symbol_result(large_id,[fold(i*2,i*2+1) for i in range(180)])
    overflow_fold=folding(big+'fn extra(n)\n    0\n')
    assert overflow_fold['error']['code']==-32602 and 'result' not in overflow_fold
    # Admission counts declarations, not output ranges: even an all-single
    # line flood cannot defeat the common 180-declaration bound.
    single=''.join(f'fn single_{i}(n)\n' for i in range(180))
    assert folding(single)==symbol_result(39,[])
    single_overflow=folding(single+'fn extra(n)\n')
    assert single_overflow['error']['code']==-32602 and 'result' not in single_overflow
    # Maximum input with many linebreaks, malformed rows and UTF-16
    # boundaries; no quadratic repeated whole-document scans.
    dense='\n'*32750+'fn z(n)\n    0'
    assert len(dense.encode())<=32768
    assert outline(dense)==symbol_result(29,[symbol('z',12,32750,3,32751,'    0')])
    assert folding(dense)==symbol_result(39,[fold(32750,32751)])
    widest='fn '+' '*(32768-7)+'z(n)'
    assert len(widest.encode())==32768
    assert outline(widest)==symbol_result(29,[symbol('z',12,0,32764,0,widest)])
    assert folding(widest)==symbol_result(39,[])
    print('PASS: exact request/diagnostic worker lifecycle, bounded Unicode document symbols, folding ranges, lexical hovers and bounded completion, grammar forms, range, refusal and real compiler correction.')
    if not runner:
        host = str(Path(__file__).with_name('insi-editor'))
        command=[host,compiler]
        sequence=b''.join([init,request('initialized',{}),symbol_request(),folding_request(),hover_request(0,4),open_doc(BAD,1),
                           symbol_request(ident=30),folding_request(ident=40),hover_request(0,4,ident=50),change_doc(GOOD,2,ascii_only=True),
                           change_doc(BAD,1),change_doc(BAD,2),query,fold_query,hover_request(0,4,ident=51),
                           # Adopt a shorter document, then discard a stale longer edit.
                           change_doc(SHORT,3),change_doc(BAD,2),folding_request(ident=41),
                           symbol_request('file:///other.insi',31),folding_request('file:///other.insi',42),
                           close,symbol_request(ident=32),folding_request(ident=43),hover_request(0,4,ident=52),
                           open_doc(TYPES,0),symbol_request(ident=33),folding_request(ident=44),
                           close,shutdown,request('exit')])
        actual=records(success(command,sequence))
        wrong=lambda ident: {'jsonrpc':'2.0','id':ident,'error':{'code':-32602,'message':'Document is not open.'}}
        typed_clear={'jsonrpc':'2.0','method':'textDocument/publishDiagnostics','params':{'uri':URI,'version':0,'diagnostics':[]}}
        short_clear={'jsonrpc':'2.0','method':'textDocument/publishDiagnostics','params':{'uri':URI,'version':3,'diagnostics':[]}}
        assert actual == [init_resp,wrong(29),wrong(39),wrong(49),err,
                          symbol_result(30,[symbol('main',12,0,3,2,'    missing(0)')]),
                          symbol_result(40,[fold(0,2)]),hover_result(50,"fn main(n)",0,3,7),fixed,
                          symbol_result(ident,[symbol('main',12,0,3,2,'    0')]),
                          symbol_result(folding_id,[fold(0,2)]),hover_result(51,"fn main(n)",0,3,7),short_clear,symbol_result(41,[fold(0,1)]),
                          wrong(31),wrong(42),clear,wrong(32),wrong(43),wrong(52),typed_clear,
                          symbol_result(33,typed),symbol_result(44,typed_folds),clear,
                          {'jsonrpc':'2.0','id':'done','result':None}]
        # A newer accepted declaration must survive a stale full replacement.
        newer=records(success(command,b''.join([init,open_doc(SHORT,1),change_doc(TYPES,2),
             change_doc(SHORT,1),hover_request(0,6),close,shutdown,request('exit')])))
        assert newer[3]==hover_result(49,'enum Shade',0,5,10)
        # Real stdio: a newer declaration set survives stale full-text edits.
        newer_completion=records(success(command,b''.join([init,completion_request(0,10),open_doc(TYPES,1),
            completion_request(2,12),change_doc(SHORT,2),change_doc(TYPES,1),completion_request(0,7),
            close,completion_request(0,7),shutdown,request('exit')])))
        assert newer_completion[1]==wrong(59)
        assert newer_completion[3]==symbol_result(59,[completion_item('Point',22,2,7,12)])
        assert newer_completion[5]==symbol_result(59,[completion_item('main',3,0,3,7)])
        assert newer_completion[7]==wrong(59)
        # Invalid header or body cannot produce a partial response.
        refusal(command,b'Content-Len\0gth: 2\r\n\r\n{}')
        refusal(command,b'Content-Length: 99999\r\n\r\n')
        refusal(command,b'Content-Length: 3\r\n\r\n{}')
        refusal(command,b'Content-Length: 2\r\nContent-Length: 2\r\n\r\n{}')
        refusal(command,b'Content-Length: 3\r\n\r\n{\0}')
        print('PASS: real native stdio session with byte-counted responses, retained-buffer symbols, folding, hover and completion, stale-version suppression and close clearing.')

if __name__ == '__main__':
    main()
