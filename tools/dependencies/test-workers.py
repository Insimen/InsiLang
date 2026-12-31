#!/usr/bin/env python3
"""Portable pure worker equivalence and bounded internal-record QA."""
import json
import subprocess
import sys
from pathlib import Path
runner=sys.argv[1]
work=Path(sys.argv[2])


def invoke(tool,data):
    return subprocess.run([runner,str(work/tool)],input=data,capture_output=True,timeout=15)


def good(tool,data):
    r=invoke(tool,data)
    assert r.returncode==0 and not r.stderr,(tool,r.returncode,r.stderr)
    return r.stdout


def bad(tool,data):
    r=invoke(tool,data)
    assert r.returncode==2 and not r.stdout and r.stderr,(tool,r.returncode,r.stdout,r.stderr)


manifest=b'format 1\ntarget wasi\nsource b.insi\nsource a.insi\nentry app.insi'
plan=good('plan-reader',manifest)
assert plan==b'target wasi\nsource b.insi\nsource a.insi\nentry app.insi\n'
a=b'module a\r\nexport fn n(k)\r\n    k'
b=b'module b\nuse a\n'
c=b'module app\nuse b\n'
assert good('role',a)==b'a\n'
assert good('role',c)==b'app\n'
graph=good('graph',b+a+b'\n'+c)
assert graph==b'3\n1\n0\n2\nb 2\na 0\napp 1\n'
record=b'json\n'+plan+graph
got=json.loads(good('render',record))
assert got=={'format':1,'scope':'direct-package-dependencies','target':'wasi','entry':'app.insi',
             'modules':[{'name':'b','path':'b.insi','dependsOn':['a']},
                        {'name':'a','path':'a.insi','dependsOn':[]},
                        {'name':'app','path':'app.insi','dependsOn':['b']}],
             'order':['a','b','app']}
text=good('render',b'text\n'+plan+graph)
assert text==b'Target: wasi\nEntry: app.insi\nDirect package dependencies (manifest order):\n  b (b.insi): a\n  a (a.insi): (none)\n  app (app.insi): b\nBuild order:\n  1. a (a.insi)\n  2. b (b.insi)\n  3. app (app.insi)\n'
# Target admission belongs to the parser. The report renderer accepts the
# normalized token supplied by a newer parser without a second target list.
assert json.loads(good('render',record.replace(b'target wasi\n',b'target windows-x64\n')))['target']=='windows-x64'
for malformed in (record[:-1],record+b'extra\n',record.replace(b'3\n1\n0\n2\n',b'3\n1\n1\n2\n'),
                  record.replace(b'b 2\n',b'b 8\n'),record.replace(b'b 2\n',b'b 1\n'),
                  record.replace(b'3\n1\n0\n2\n',b'3\n0\n1\n2\n'),
                  record.replace(b'app 1\n',b'other 1\n')):
    bad('render',malformed)
bad('role',b'module a\nmodule b\n')
bad('role',b'fn a(n)\n    n\nmodule a\n')
bad('graph',b'module a\nuse b\nmodule b\nuse a\nmodule app\n')
print('PASS: WASI manifest, role, real graph planner, text/JSON renderer and internal-record refusal.')
