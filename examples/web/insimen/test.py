"""Run against a freshly built directory; Python is a test dependency only."""
import http.client
import json
import pathlib
import subprocess
import sys
import time
from html.parser import HTMLParser

work = pathlib.Path(sys.argv[1]).resolve()
port = int(sys.argv[2])
assert 1024 <= port <= 65535
checks = 0


class ReadPage(HTMLParser):
    def __init__(self, body):
        super().__init__()
        self.links = []
        self.text = []
        self.tags = []
        self.feed(body.decode())
        self.close()

    def handle_starttag(self, tag, attrs):
        self.tags.append(tag)
        if tag == 'a':
            self.links.append(dict(attrs)['href'])

    def handle_data(self, data):
        self.text.append(data)


def request(method, path):
    conn = http.client.HTTPConnection('127.0.0.1', port, timeout=2)
    try:
        conn.request(method, path)
        response = conn.getresponse()
        return response.status, dict(response.getheaders()), response.read()
    finally:
        conn.close()


def check(method, path, expected):
    global checks
    status, headers, body = request(method, path)
    assert status == expected, (method, path, status, expected)
    assert headers['X-Content-Type-Options'] == 'nosniff'
    if method not in ('HEAD', 'OPTIONS'):
        assert int(headers['Content-Length']) == len(body)
    checks += 1
    return headers, body


def run():
    _, index = check('GET', '/services', 200)
    assert ReadPage(index).links == ['/services/drive', '/services/jobs', '/services/page/2']
    _, following = check('GET', '/services/page/2', 200)
    assert ReadPage(following).links == ['/services/books', '/services/page/1']
    data = []
    for page in (1, 2):
        _, raw = check('GET', f'/api/services/page/{page}', 200)
        listing = json.loads(raw)
        assert (listing['page'], listing['pages'], listing['total']) == (page, 2, 3)
        data.extend(listing['items'])
    assert [r['slug'] for r in data] == ['drive', 'jobs', 'books']
    for item in data:
        path = '/services/' + item['slug']
        _, html = check('GET', path, 200)
        page = ReadPage(html)
        assert item['title'] in page.text and item['description'] in page.text
        assert page.links == ['/services'] and 'script' not in page.tags
        if item['slug'] == 'books':
            assert b'Books &amp; comics.' in html
        _, raw = check('GET', '/api' + path, 200)
        assert json.loads(raw) == item
    for stem in ('/services', '/api/services'):
        for suffix in ('', '/page/1', '/page/2', '/books'):
            path = stem + suffix
            headers, body = check('GET', path, 200)
            assert headers['Content-Type'].startswith('application/json' if stem.startswith('/api') else 'text/html')
            head, blank = check('HEAD', path, 200)
            assert not blank and head['Content-Length'] == headers['Content-Length']
            options, blank = check('OPTIONS', path, 204)
            assert not blank and options['Allow'] == 'GET, HEAD, OPTIONS'
            denied, _ = check('DELETE', path, 405)
            assert denied['Allow'] == options['Allow']
        for suffix in ('/missing', '/page/0', '/page/01', '/page/3', '/page/no', '/page/99999', '/extra/path', '/'):
            check('GET', stem + suffix, 404)
        check('OPTIONS', stem + '/missing', 404)
        response, blank = check('HEAD', stem + '/missing', 404)
        assert not blank and int(response['Content-Length']) > 0
    check('GET', '/', 404)
    assert json.loads(check('GET', '/api/services', 200)[1])['total'] == 3


with subprocess.Popen([str(work / 'server')], stderr=subprocess.PIPE) as proc:
    try:
        for _ in range(60):
            if proc.poll() is not None:
                raise RuntimeError(f'Listener exited: {proc.stderr.read()!r}')
            try:
                if request('GET', '/services')[0] == 200:
                    break
            except ConnectionRefusedError:
                time.sleep(.05)
        else:
            raise RuntimeError('Listener never became ready')
        run()
        assert proc.poll() is None
    finally:
        proc.terminate()
        proc.wait(timeout=3)
print(f'{checks} HTTP exchanges passed on loopback.')
