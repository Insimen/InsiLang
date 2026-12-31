"""Independent synthetic-data reference; application implementation is InsiLang."""
import csv
import io
import json
import random
import subprocess
import sys

if len(sys.argv) not in (2, 4):
    raise SystemExit('usage: test-oracle.py NATIVE [WASI_RUNNER WASM]')
targets = [[sys.argv[1]]]
if len(sys.argv) == 4:
    targets.append(sys.argv[2:])
backends = 'native/WASI' if len(targets) == 2 else 'native'
HEADER = ["id", "name", "count"]


def table(rows, line="\n", quoting=csv.QUOTE_MINIMAL, final=True):
    buf = io.StringIO(newline="")
    wr = csv.writer(buf, lineterminator=line, quoting=quoting)
    wr.writerow(HEADER)
    wr.writerows(rows)
    value = buf.getvalue()
    if not final:
        value = value[:-len(line)]
    return value.encode("utf-8")


def reference(data):
    # Only valid inputs are passed here. Python's strict CSV parser is
    # independent of the production parser and decoded quote handling.
    assert len(data) <= 61440
    records = list(csv.reader(io.StringIO(data.decode("utf-8"), newline=""), strict=True))
    assert records[0] == HEADER
    assert len(records) <= 257
    items = []
    known = set()
    for ident, name, count in records[1:]:
        ident = int(ident)
        count = int(count)
        assert 1 <= ident <= 2147483647 and ident not in known
        assert 1 <= len(name.encode("utf-8")) <= 256
        assert -1000000 <= count <= 1000000
        items.append({"id": ident, "name": name, "count": count})
        known.add(ident)
    items.sort(key=lambda row: row["id"])
    return {"version": "csv-report-v1", "items": items,
            "totals": {"rows": len(items), "count": sum(row["count"] for row in items)}}


def good(label, data):
    expected = reference(data)
    results = []
    for target in targets:
        proc = subprocess.run(target, input=data, capture_output=True, timeout=15)
        assert proc.returncode == 0, (label, target, proc.returncode, proc.stderr)
        assert proc.stderr == b"", (label, target, proc.stderr)
        assert proc.stdout.endswith(b"\n"), (label, "newline")
        assert json.loads(proc.stdout) == expected, (label, "reference mismatch")
        results.append(proc.stdout)
    if len(results) == 2:
        assert results[0] == results[1], (label, "native/WASI bytes differ")
    return results[0]


def bad(label, data, code, record):
    expect = f"CSV-REPORT-E{code} record {record}\n".encode()
    for target in targets:
        proc = subprocess.run(target, input=data, capture_output=True, timeout=15)
        assert proc.returncode == 2, (label, target, proc.returncode, proc.stderr)
        assert proc.stdout == b"", (label, "partial stdout", proc.stdout[:80])
        assert proc.stderr == expect, (label, target, proc.stderr, expect)


# Admit exact byte limit using many names, but remain beneath field and row bounds.
def size_case(size):
    rows = [(i + 1, "x", -i) for i in range(240)]
    extra = size - len(table(rows))
    assert 0 <= extra <= 240 * 255
    for i in range(240):
        amount = min(255, extra)
        ident, name, count = rows[i]
        rows[i] = (ident, name + "x" * amount, count)
        extra -= amount
    result = table(rows)
    assert len(result) == size
    return result


valid = [
    ("empty table", table([])),
    ("header-only EOF", table([], final=False)),
    ("quoted header and numeric fields", table([("00001", "a", "-000000")], quoting=csv.QUOTE_ALL)),
    ("quoted commas", table([(1, "tea, green", 3)])),
    ("literal quotes and backslashes", table([(1, 'a"b\\c', 1)])),
    ("UTF-8 and order", table([(10, "Café", 5), (2, "雪😀é", -4), (1, "ไทย", 6)])),
    ("CRLF rows", table([(3, "alpha", 0), (1, "beta", 10)], line="\r\n")),
    ("quoted CRLF, CR and LF", table([(1, "a\r\nb\rc\nd", 1)], line="\r\n")),
    ("tab in name", table([(1, "a\tb", 0)])),
    ("space-only name", table([(1, "  ", -5)])),
    ("no final LF", table([(1, "done", -1)], final=False)),
    ("numeric extrema", table([(2147483647, "max", 1000000), (1, "min", -1000000)])),
    ("256-byte ASCII name", table([(1, "A" * 256, 0)])),
    ("256-byte multibyte name", table([(1, "é" * 128, 0)])),
    ("decoded 256 quotes", table([(1, '"' * 256, 0)])),
    ("pair crossing midpoint", table([(1, "x" * 127 + '"' * 129, -1)])),
    ("maximum positive total", table([(i + 1, f"Item {i}", 1000000) for i in reversed(range(256))])),
    ("maximum negative total", table([(i + 1, "x", -1000000) for i in range(256)])),
    ("exact byte limit", size_case(61440)),
]
rng = random.Random(2027)
for case in range(12):
    ids = rng.sample(range(1, 200000), 8 + case)
    names = ["Café", "雪", "x,y", 'a"b', "a\\b", "👋", "a\r\nb", "a\tb", "x y"]
    rows = [(ident, rng.choice(names) + str(i), rng.randint(-1000000, 1000000))
            for i, ident in enumerate(ids)]
    rng.shuffle(rows)
    valid.append((f"seeded synthetic {case}", table(rows, line="\r\n" if case % 2 else "\n")))

for label, data in valid:
    good(label, data)
same = [(11, "ten", 2), (2, "a", -5), (4, "b, c", 7)]
assert good("permutation original", table(same)) == good("permutation reversed", table(list(reversed(same)), line="\r\n"))
pfx = b"id,name,count\n"
invalid = [
    ("byte bound", size_case(61441), 1, 0),
    ("invalid UTF-8 continuation", pfx + b"1,\x80,0\n", 2, 0),
    ("invalid UTF-8 overlong", pfx + b"1,\xc0\xaf,0\n", 2, 0),
    ("invalid UTF-8 surrogate", pfx + b"1,\xed\xa0\x80,0\n", 2, 0),
    ("invalid UTF-8 truncated", pfx + b"1,\xf0\x9f,0\n", 2, 0),
    ("empty file", b"", 3, 0),
    ("wrong header", b"id,title,count\n", 3, 0),
    ("header reordered", b"name,id,count\n", 3, 0),
    ("BOM", b"\xef\xbb\xbf" + pfx, 3, 0),
    ("extra header", b"id,name,count,extra\n", 3, 0),
    ("invalid header quote", b'id,"name,count\n', 3, 0),
    ("unterminated data quote", pfx + b'1,"broken,2\n', 4, 1),
    ("quote in plain field", pfx + b'1,ba"d,2\n', 4, 1),
    ("trailing data after quote", pfx + b'1,"x"y,2\n', 4, 1),
    ("bare record CR", pfx + b"1,x,2\r", 4, 1),
    ("NUL", pfx + b"1,x\0,2\n", 4, 1),
    ("DEL", pfx + b"1,x\x7f,2\n", 4, 1),
    ("CSV parser oversized", pfx + b"1," + b"x" * 4097 + b",2\n", 4, 1),
    ("missing column", pfx + b"1,x\n", 5, 1),
    ("extra column", pfx + b"1,x,2,3\n", 5, 1),
    ("blank record after valid row", pfx + b"1,x,2\n\n", 5, 2),
    ("zero ID", pfx + b"0,x,1\n", 6, 1),
    ("negative ID", pfx + b"-1,x,1\n", 6, 1),
    ("plus ID", pfx + b"+1,x,1\n", 6, 1),
    ("ID overflow", pfx + b"2147483648,x,1\n", 6, 1),
    ("ID lexical limit", pfx + b"00000000001,x,1\n", 6, 1),
    ("invalid ID quotes", pfx + b'"1""2",x,1\n', 6, 1),
    ("empty name", pfx + b"1,,0\n", 7, 1),
    ("quoted empty name", pfx + b'1,"",0\n', 7, 1),
    ("name exceeds byte limit", table([(1, "é"*129, 0)]), 7, 1),
    ("count plus", pfx + b"1,x,+1\n", 8, 1),
    ("count missing", pfx + b"1,x,\n", 8, 1),
    ("count minus only", pfx + b"1,x,-\n", 8, 1),
    ("count decimal", pfx + b"1,x,1.2\n", 8, 1),
    ("count too high", pfx + b"1,x,1000001\n", 8, 1),
    ("count too low", pfx + b"1,x,-1000001\n", 8, 1),
    ("count lexical limit", pfx + b"1,x,00000001\n", 8, 1),
    ("duplicate numeric canonical ID", pfx + b'1,x,2\n"0001",y,3\n', 9, 2),
    ("duplicate at maximum capacity", table([(i+1, "x", 0) for i in range(255)] + [(1, "y", 0)]), 9, 256),
    ("too many rows", table([(i+1, "x", 0) for i in range(257)]), 11, 257),
]
for label, data, code, record in invalid:
    bad(label, data, code, record)
print(f"PASS: {len(valid)+2} valid reports and {len(invalid)} precise refusals on {backends}, no partial stdout.")
