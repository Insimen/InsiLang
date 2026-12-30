"""Native HTTP behavior (no server-side Python and no pip dependencies)."""
import http.client
import json
from html.parser import HTMLParser
from pathlib import Path
import subprocess
import sys
import time

work = Path(sys.argv[1]).resolve()
port = int(sys.argv[2])
rates = {"tripod": 425, "recorder": 750, "lamp": 180, "scope": 920}
checks = 0


class Page(HTMLParser):
    def __init__(self, raw):
        super().__init__()
        self.links, self.words = [], []
        self.feed(raw.decode())
        self.close()

    def handle_starttag(self, tag, attrs):
        if tag == 'a':
            self.links.append(dict(attrs)['href'])

    def handle_data(self, text):
        self.words.append(text)


def exchange(method, url):
    con = http.client.HTTPConnection('127.0.0.1', port, timeout=3)
    try:
        con.request(method, url)
        r = con.getresponse()
        return r.status, dict(r.getheaders()), r.read()
    finally:
        con.close()


def check(method, url, expected):
    global checks
    status, headers, body = exchange(method, url)
    assert status == expected, (method, url, status, expected, body[:100])
    if method == 'HEAD' or expected == 204:
        assert not body
    else:
        assert int(headers['Content-Length']) == len(body)
    checks += 1
    return headers, body


def run():
    for page, expected in ((1, ['tripod', 'recorder']), (2, ['lamp', 'scope'])):
        j = json.loads(check('GET', f'/api/gear/page/{page}', 200)[1])
        assert [row['slug'] for row in j['items']] == expected
        assert j['total'] == 4 and j['pages'] == 2
        next_page = 3 - page
        page_links = Page(check('GET', f'/gear/page/{page}', 200)[1]).links
        assert page_links == [f'/gear/{x}' for x in expected] + [f'/gear/page/{next_page}']
        for row in j['items']:
            base = '/gear/' + row['slug']
            header, body = check('GET', base, 200)
            detail = Page(body)
            assert row['title'] in detail.words and row['description'] in detail.words
            assert detail.links == ['/gear']
            assert check('HEAD', base, 200)[0]['Content-Length'] == header['Content-Length']
            assert json.loads(check('GET', '/api' + base, 200)[1]) == row
    for bad in ['/services', '/api/services', '/api/gear/', '/gear/', '/gear/page/0',
                '/gear//lamp', '/other/gear', '/gear/page/3', '/api/api/gear']:
        check('GET', bad, 404)
    assert 'Equipment' in Page(check('GET', '/estimate', 200)[1]).words
    for item, daily in rates.items():
        for days in range(1, 31):
            q = f'item={item}&days={days}'
            raw = check('GET', '/api/estimate?' + q, 200)[1]
            assert json.loads(raw) == dict(item=item, days=days, daily_cents=daily,
                                           total_cents=days * daily, currency='USD')
            reverse = f'days={days}&item={item}'
            assert check('GET', '/api/estimate?' + reverse, 200)[1] == raw
            words = Page(check('GET', '/estimate?' + q, 200)[1]).words
            cents = daily * days
            assert f'USD {cents // 100}.{cents % 100:02d}' in words
    for query in ['', '?', '?days=1', '?item=tripod', '?item=&days=1',
                  '?item=tripod&days=', '?item=tripod&days=00', '?item=tripod&days=0',
                  '?item=tripod&days=31', '?item=tripod&days=1.5', '?item=tripod&days=-1',
                  '?item=tripod&days=01', '?item=tripod&days=1&days=2', '?item=tripod&days=1&',
                  '?item=tripod&&days=1','?item=tripod&item=lamp','?days=1&days=2',
                  '?other=tripod&days=1','?ITEM=tripod&days=1','?item=x%20y&days=1',
                  '?item=tripod&days=1=0', '?item=tripod&days=99999999999999999999',
                  '?item=' + 'a' * 65 + '&days=1', '?item=' + 'a' * 250 + '&days=1']:
        check('GET', '/api/estimate' + query, 400)
    assert 'Change your selection' in Page(check('GET', '/estimate?item=lamp&days=31', 400)[1]).words
    for base in ('/estimate', '/api/estimate'):
        path = base + '?days=12&item=lamp'
        h = check('GET', path, 200)[0]
        assert check('HEAD', path, 200)[0]['Content-Length'] == h['Content-Length']
        for method, code in [('OPTIONS', 204), ('POST', 405), ('DELETE', 405)]:
            assert check(method, path, code)[0]['Allow'] == 'GET, HEAD, OPTIONS'
        check('GET', base + '?days=2&item=absent', 404)
    assert json.loads(check('GET', '/api/estimate?days=7&item=scope', 200)[1])['total_cents'] == 6440


with subprocess.Popen([str(work / 'server')]) as server:
    try:
        for _ in range(60):
            if server.poll() is not None:
                raise RuntimeError('Listener exited before readiness')
            try:
                if exchange('GET', '/gear')[0] == 200:
                    break
            except ConnectionRefusedError:
                time.sleep(.05)
        else:
            raise RuntimeError('Listener did not become ready')
        run()
        assert server.poll() is None
    finally:
        server.terminate()
        server.wait(timeout=3)
print(f'{checks} native HTTP exchanges passed; all 120 item/day combinations verified.')
