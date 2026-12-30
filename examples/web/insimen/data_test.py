"""Check the optional module independently of the Insimen example's content."""
from pathlib import Path
from tempfile import TemporaryDirectory
import subprocess
import sys
import json

example = Path(__file__).resolve().parent
root = example.parents[2]
ic = Path(sys.argv[1]).resolve()
modules = ('stdlib/native/io', 'stdlib/native/utf8', 'stdlib/native/web',
           'stdlib/web/views', 'stdlib/web/request', 'stdlib/web/response',
           'stdlib/web/rest', 'stdlib/web/pages')
prefix = b'\n'.join((root / (p + '.insi')).read_bytes() for p in modules)
suffix = (root / 'stdlib/web/directory.insi').read_bytes()
model = (example / 'services.insi').read_text()


def with_count(n):
    return model.replace('directory_count(unused)\n    3', 'directory_count(unused)\n    ' + str(n))


with TemporaryDirectory() as temp:
    case = Path(temp) / 'case'

    def build(data, entry):
        contents = b'\n'.join((prefix, data.encode(), suffix, (example / (entry + '.insi')).read_bytes()))
        case.write_bytes(subprocess.run([ic], input=contents, capture_output=True, check=True).stdout)
        case.chmod(0o700)

    cases = [(model, True), (with_count(0), True), (with_count(129), False),
             (model.replace('    2\n', '    0\n'), False),
             (model.replace('    2\n', '    17\n'), False),
             (model.replace('"drive"', '"jobs"'), False),
             (model.replace('"drive"', '"bad/slug"'), False),
             (model.replace('"drive"', '"' + 'd' * 65 + '"'), False),
             (model.replace('"Insi Drive"', '""'), False),
             (model.replace('"Insimen services"', '""'), False),
             (model.replace('File storage and sharing.', 'Dokumen & arsip.'), True)]
    for source, valid in cases:
        build(source, 'check')
        proc = subprocess.run([case], input=b'', capture_output=True)
        assert (proc.returncode == 0, proc.stdout) == (valid, b'ok' if valid else b'')

    build(with_count(0), 'app')
    def body(path):
        data = f'GET {path} HTTP/1.1\r\nHost: localhost\r\n\r\n'.encode()
        return subprocess.run([case], input=data, capture_output=True, check=True).stdout.split(b'\r\n\r\n', 1)[1]

    assert b'<p>No services listed.</p>' in body('/services')
    assert json.loads(body('/api/services')) == {'page': 1, 'pages': 1, 'total': 0, 'items': []}
    print(f'{len(cases)} compiled data preflights and 2 empty representations passed.')

# Same 16 UTF-8 records: a four-row page fits the conservative output
# budget, while a five-row page does not. The source never writes a response.
with TemporaryDirectory() as work:
    exe = Path(work) / 'check'
    data = b'x' * 1024 + ''.join(f'{i:02}' for i in range(16)).encode()
    fixture = """fn directory_heading(unused) -> text
    "Public list"
fn directory_count(unused)
    16
fn directory_page_size(unused)
    SIZE
fn directory_field(row, column) -> [byte]
    if column == 0
        bytes(1024 + row * 2, 2)
    else
        bytes(0, 1024)
"""
    for size, expected in [(4, True), (5, False)]:
        source = b'\n'.join([prefix, fixture.replace('SIZE', str(size)).encode(), suffix,
                             (example / 'check.insi').read_bytes()])
        exe.write_bytes(subprocess.run([ic], input=source, capture_output=True, check=True).stdout)
        exe.chmod(0o700)
        result = subprocess.run([exe], input=data, capture_output=True)
        assert (result.returncode == 0) is expected
print('2 worst-case output budget preflights passed.')
