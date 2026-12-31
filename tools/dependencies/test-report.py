#!/usr/bin/env python3
"""Synthetic package dependency report oracle. No outside package data."""
import hashlib
import json
import os
import random
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

TOOL=Path(sys.argv[1]).resolve()


def run(*args,cwd=None):
    return subprocess.run([str(TOOL),*map(str,args)],cwd=cwd,capture_output=True,timeout=20)


def good(*args,cwd=None):
    r=run(*args,cwd=cwd)
    assert r.returncode==0 and not r.stderr,(r.returncode,r.stderr)
    return r.stdout


def bad(*args,token=None,cwd=None):
    r=run(*args,cwd=cwd)
    assert r.returncode==2 and not r.stdout and r.stderr,(r.returncode,r.stdout,r.stderr)
    if token is not None:
        assert token.encode() in r.stderr,r.stderr


def manifest(root,paths,target='linux-x64',nl='\n',final=True):
    rows=['format 1','target '+target]+['source '+p for p in paths[:-1]]+['entry '+paths[-1]]
    (root/'insi.package').write_bytes((nl.join(rows)+(nl if final else '')).encode())
    return root/'insi.package'


def write(root,path,data):
    p=root/path
    p.parent.mkdir(parents=True,exist_ok=True)
    p.write_bytes(data.encode() if isinstance(data,str) else data)


def expected(names,paths,deps,target):
    remain=names[:]
    order=[]
    while remain:
        valid=next((n for n in remain if (n!='app' or len(remain)==1)
                    and all(dep in order for dep in deps[n])),None)
        assert valid is not None
        order.append(valid)
        remain.remove(valid)
    return {'format':1,'scope':'direct-package-dependencies','target':target,
            'entry':paths[-1],
            'modules':[{'name':n,'path':p,'dependsOn':[d for d in names if d in deps[n]]}
                       for n,p in zip(names,paths)],'order':order}


def snapshot(root):
    return {str(p.relative_to(root)):hashlib.sha256(p.read_bytes()).hexdigest()
            for p in root.rglob('*') if p.is_file()}


def main(root):
    assert good('--help').startswith(b'Usage:')
    bad('--unknown');bad();bad('--json')
    base=root/'base';base.mkdir()
    paths=['lib/num-1.insi','app.insi']
    deps={'number':[],'app':['number']}
    # Invalid body names are intentionally outside report scope.
    write(base,paths[0],'// file header\r\nmodule number\r\nexport fn score(n)\r\n    not_checked(n)')
    write(base,paths[1],'module app\nuse number // direct\nfn main(n)\n    missing(0)\n')
    m=manifest(base,paths,nl='\r\n',final=False)
    write(base,'insi.lock','unrelated lock stays byte-identical\n')
    before=snapshot(base)
    target='linux-x64'
    obj=expected(['number','app'],paths,deps,target)
    exact=good('--json',m)
    assert json.loads(exact)==obj
    text='Target: linux-x64\nEntry: app.insi\nDirect package dependencies (manifest order):\n  number (lib/num-1.insi): (none)\n  app (app.insi): number\nBuild order:\n  1. number (lib/num-1.insi)\n  2. app (app.insi)\n'
    assert good(m)==text.encode()
    assert good('--text','insi.package',cwd=base)==text.encode()
    assert good('--json',m)==exact
    if sys.platform=='darwin':
        physical=str(m.resolve())
        for prefix in ('/private/tmp/','/private/var/'):
            if physical.startswith(prefix):
                alias=Path(physical[len('/private'):])
                assert good('--json',alias)==exact
                assert good('--json',physical)==exact
    assert snapshot(base)==before
    moved=root/'relocated package';shutil.copytree(base,moved)
    assert good('--json',moved/'insi.package')==exact
    for target in ('linux-arm64','macos-arm64-object','wasi','windows-x64'):
        manifest(base,paths,target)
        assert json.loads(good('--json',m))==expected(['number','app'],paths,deps,target)

    # Independently generate DAGs, permute manifest order, and compute the
    # first-ready stable order. Direct edges are listed in manifest order.
    rng=random.Random(0x15A69)
    graph=root/'dag';graph.mkdir()
    for t in range(20):
        count=15 if t==19 else rng.randrange(1,16)
        names=[f'm{i}' for i in range(count)]
        deps={n:[d for d in names[:i] if rng.randrange(3)==0] for i,n in enumerate(names)}
        deps['app']=[n for n in names if rng.randrange(2)==0]
        rng.shuffle(names);names+=['app']
        paths=[f'mod/{n}.insi' for n in names]
        for i,(n,p) in enumerate(zip(names,paths)):
            uses=deps[n][:];rng.shuffle(uses)
            nl='\r\n' if i%2 else '\n'
            rows=['// staged module','module '+n]+['use '+dep+' // direct edge' for dep in uses]+['fn value(n)','    n']
            write(graph,p,nl.join(rows)+(nl if i%3==0 else ''))
        target=('linux-x64','wasi','linux-arm64','macos-arm64-object','windows-x64')[t%5]
        gm=manifest(graph,paths,target)
        actual=json.loads(good('--json',gm))
        assert actual==expected(names,paths,deps,target),actual
    # An entry-only package, no artificial dependency or self-edge.
    only=root/'only';only.mkdir()
    write(only,'main.insi','module app\nfn main(n)\n    n')
    om=manifest(only,['main.insi'])
    assert json.loads(good('--json',om))==expected(['app'],['main.insi'],{'app':[]},'linux-x64')

    # No partial report for malformed plans, source role, or graph.
    invalid=root/'invalid';invalid.mkdir()
    paths=['a.insi','b.insi','app.insi']
    def fill(a='module a\n',b='module b\n',app='module app\n'):
        for p,s in zip(paths,[a,b,app]):
            write(invalid,p,s)
        return manifest(invalid,paths)
    for a,b,app,code in (
        ('module a\nuse b\n','module b\nuse a\n','module app\n','MOD 41'),
        ('module a\nuse absent\n','module b\n','module app\n','MOD 21'),
        ('module a\nuse a\n','module b\n','module app\n','MOD 21'),
        ('module a\nuse app\n','module b\n','module app\n','MOD 21'),
        ('module a\n','module b\nuse a\nuse a\n','module app\n','MOD 21'),
        ('module a\n','module a\n','module app\n','MOD 20'),
        ('module a\nmodule extra\n','module b\n','module app\n','expected one module'),
        ('fn value(n)\n    n\nmodule a\n','module b\n','module app\n','expected one module'),
        ('module a\nuse b extra\n','module b\n','module app\n','MOD 11'),
        ('module app\n','module b\n','module app\n','only entry'),
        ('module a\n','module b\n','module other\n','entry must declare'),
    ):
        m=fill(a,b,app)
        bad('--json',m,token=code)
    m=fill();(invalid/'b.insi').unlink()
    bad('--json',m,token='input path does not exist')
    m=fill()
    for directive in ('source ../outside.insi','source /outside.insi',
                      'source $HOME/other.insi','source a.insi\nsource a.insi'):
        m.write_text('format 1\ntarget linux-x64\n'+directive+'\nentry app.insi\n')
        bad('--json',m,token='PKG')
    m.write_text('format 1\ntarget unsupported\nentry app.insi\n')
    bad('--json',m,token='PKG 16')
    m.write_text('format 1\ntarget linux-x64\nsource a.insi\n')
    bad('--json',m,token='PKG 17')
    m.write_bytes(b'#'+b'x'*16384)
    bad('--json',m,token='input exceeds limit')

    m=fill()
    (invalid/'a.insi').rename(invalid/'real.insi')
    (invalid/'a.insi').symlink_to('real.insi')
    bad('--json',m,token='without symlink traversal')
    (invalid/'a.insi').unlink()
    (invalid/'real.insi').rename(invalid/'a.insi')
    (invalid/'link.package').symlink_to('insi.package')
    bad('--json',invalid/'link.package',token='without symlink traversal')
    odd=invalid/'newline.insi\n';odd.write_text('module a\n')
    (invalid/'a.insi').unlink();(invalid/'a.insi').symlink_to(odd.name)
    bad('--json',m,token='line break in path')
    (invalid/'a.insi').unlink()
    odd_cr=invalid/'carriage.insi\r';odd_cr.write_text('module a\n')
    (invalid/'a.insi').symlink_to(odd_cr.name)
    bad('--json',m,token='line break in path')
    (invalid/'a.insi').unlink()
    raw_manifest=invalid/'raw.package\n';raw_manifest.write_bytes(m.read_bytes())
    bad('--json',raw_manifest,token='line break in path')
    write(invalid,'a.insi','module a\n'+' '*65536)
    bad('--json',m,token='input exceeds limit')
    m=fill('module a\n'+' '*32768,'module b\n'+' '*32768,'module app\n')
    bad('--json',m,token='combined source exceeds')
    many=root/'many';many.mkdir()
    paths=[f'm{i}.insi' for i in range(16)]+['app.insi']
    for i,p in enumerate(paths[:-1]):write(many,p,f'module m{i}\n')
    write(many,paths[-1],'module app\n')
    bad('--json',manifest(many,paths),token='16-module limit')
    print('PASS: dependency report deterministic text/JSON, five targets, 20 DAGs, relocation, explicit graph-only scope, input/role/graph refusal and no package writes.')


if __name__=='__main__':
    with tempfile.TemporaryDirectory() as d:
        main(Path(d))
