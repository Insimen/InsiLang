"""Independent deterministic synthetic keyword-ranking reference."""
import json
import random
import re
import subprocess
import sys

assert len(sys.argv) in (2, 4)
targets = [[sys.argv[1]]]
if len(sys.argv) == 4:
    targets.append(sys.argv[2:])
backend = "native/WASI" if len(targets) == 2 else "native"
word = re.compile(r"[0-9A-Za-z\u00A0-\U0010FFFF]+")
fold = str.maketrans("ABCDEFGHIJKLMNOPQRSTUVWXYZ", "abcdefghijklmnopqrstuvwxyz")


def request(query, items, limit=100, escaped=False):
    return json.dumps({"version": "keyword-rank-v1", "query": query, "items": items,
                       "limit": limit}, ensure_ascii=escaped, separators=(",", ":")).encode("utf-8")


def item(id, title):
    return {"id": id, "title": title}


def terms(text):
    return {m.group().translate(fold) for m in word.finditer(text)}


def reference(data):
    obj = json.loads(data)
    query = terms(obj["query"])
    assert 1 <= len(query) <= 8 and len(obj["items"]) <= 256
    results = []
    for row in obj["items"]:
        score = len(query.intersection(terms(row["title"])))
        if score:
            results.append({"id": row["id"], "title": row["title"], "score": score})
    results.sort(key=lambda row: (-row["score"], row["id"]))
    total = len(results)
    results = results[:obj["limit"]]
    return {"version": "keyword-rank-v1", "terms": len(query), "total": total,
            "count": len(results), "items": results}


def good(label, data):
    expect = reference(data)
    output = []
    for target in targets:
        proc = subprocess.run(target, input=data, capture_output=True, timeout=20)
        assert proc.returncode == 0, (label, proc.returncode, proc.stderr)
        assert proc.stderr == b"", (label, proc.stderr)
        assert proc.stdout.endswith(b"\n")
        assert json.loads(proc.stdout) == expect, (label, json.loads(proc.stdout), expect)
        output.append(proc.stdout)
    assert all(x == output[0] for x in output), (label, "native/WASI output differs")
    return output[0]


def bad(label, data, code, index):
    expect = f"KEYWORD-RANK-E{code} item {index}\n".encode()
    for target in targets:
        proc = subprocess.run(target, input=data, capture_output=True, timeout=20)
        assert proc.returncode == 2, (label, target, proc.returncode, proc.stderr)
        assert proc.stdout == b"", (label, "partial stdout")
        assert proc.stderr == expect, (label, target, proc.stderr, expect)


def pad(data, size):
    assert len(data) <= size
    return data + b" " * (size - len(data))


valid = [
    ("empty catalog", request("red", [])),
    ("no match", request("red", [item(1, "green")])),
    ("ASCII case and whole word", request("RED", [item(4, "redwood"), item(2, "Red"), item(1, "pre-red"), item(3, "rEd2")])),
    ("ASCII punctuation separators", request("a_b-c/d", [item(1, "a:b;c d"), item(2, "abc"), item(3, "a_b"), item(4, "!?")])),
    ("numbers and boundaries", request("100 20", [item(4, "100 200"), item(1, "100,20"), item(2, "x100"), item(3, "20")])),
    ("duplicate query and title words", request("a A a b", [item(1, "a a a"), item(2, "a b b"), item(3, "b")])),
    ("non-ASCII exact case", request("café", [item(1, "Café"), item(2, "CAFÉ"), item(3, "cafe")])),
    ("no normalization", request("é", [item(1, "é"), item(2, "e\u0301")])),
    ("combining scalar literal", request("e\u0301", [item(1, "é"), item(2, "e\u0301")])),
    ("CJK exact run", request("雪 山", [item(1, "雪山"), item(2, "雪 山"), item(3, "雪")])),
    ("emoji literal", request("🌲", [item(1, "🌲"), item(2, "🌲🌲"), item(3, "tree-🌲")])),
    ("non-ASCII punctuation kept", request("red—blue", [item(1, "RED—BLUE"), item(2, "red-blue")])),
    ("NBSP treated as non-ASCII literal", request("red\u00a0blue", [item(1, "red blue"), item(2, "RED\u00a0BLUE")])),
    ("escaped quote and backslash separators", request('a"b\\c', [item(1, 'a"b\\c'), item(2, "ab")])),
    ("literal Unicode and bounds", request("𐍈 雪", [item(1, "𐍈 雪"), item(2, "雪")], escaped=False)),
    ("escaped Unicode and surrogate pairs", request("𐍈 雪", [item(1, "𐍈 雪"), item(2, "雪")], escaped=True)),
    ("eight distinct terms", request("a b c d e f g h", [item(1, "h g f e d c b a"), item(2, "g a")])),
    ("128-byte query", request("a"*128, [item(1, "a"*128), item(2, "a"*129)])),
    ("256-byte title", request("a", [item(1, "a " + "x"*254), item(2, "x"*256)])),
    ("256 UTF-8 raw bytes", request("é"*64, [item(1, "é"*64 + " " + "x"*127)])),
    ("ID extremes and limit", request("x", [item(2147483647, "x"), item(1, "x"), item(7, "x")], 2)),
    ("all 256 titles ranked", request("x", [item(i+1, "x") for i in reversed(range(256))], 100)),
    ("exact byte limit", pad(request("a", [item(1, "a")]), 61440)),
]
rng = random.Random(2027)
vocab = ["Alpha", "red", "redwood", "雪", "CAFÉ", "café", "🌲", "a-b", "é", "e\u0301", "19", "alpha—red"]
for i in range(10):
    query = " ".join(rng.sample(vocab[:7], 1 + i % 6))
    rows = [item(id, rng.choice(vocab) + " " + rng.choice(vocab)) for id in rng.sample(range(1, 99999), 12 + i)]
    rng.shuffle(rows)
    valid.append((f"seeded query {i}", request(query, rows, limit=1+i)))
for label, data in valid:
    good(label, data)

same = [item(4, "a B"), item(1, "a"), item(3, "b"), item(2, "a b")]
assert good("original permutation", request("A b", same)) == good("reordered permutation", request("b a B", list(reversed(same))))
assert good("literal scalar representation", request("𐍈 雪", [item(1, "𐍈 雪")])) == good("escaped scalar representation", request("𐍈 雪", [item(1, "𐍈 雪")], escaped=True))

obj = {"version":"keyword-rank-v1","query":"a","items":[],"limit":100}
def change(**kwargs):
    return json.dumps(obj | kwargs, separators=(",", ":"), ensure_ascii=False).encode()

invalid = [
    ("byte limit +1", pad(request("a", []),61441),1,0),
    ("invalid UTF-8", b'{"version":"keyword-rank-v1","query":"\x80","items":[],"limit":1}',2,0),
    ("overlong UTF-8", b'{"version":"keyword-rank-v1","query":"\xc0\xaf","items":[],"limit":1}',2,0),
    ("malformed JSON", b'{"version":',3,0),
    ("trailing JSON", request("a", [])+b"0",3,0),
    ("wrong version", change(version="keyword-rank-v2"),3,0),
    ("missing key", b'{"version":"keyword-rank-v1","query":"a","items":[]}',3,0),
    ("extra key", change(extra=1),3,0),
    ("duplicate required version", b'{"version":"keyword-rank-v1","version":"keyword-rank-v1","items":[],"limit":1}',3,0),
    ("items not array", change(items={}),3,0),
    ("zero limit", change(limit=0),4,0),
    ("limit over bound", change(limit=101),4,0),
    ("limit string", change(limit="1"),4,0),
    ("fractional limit", change(limit=1.5),4,0),
    ("empty query", change(query=""),5,0),
    ("query punctuation only", change(query=" -_! "),5,0),
    ("query wrong type", change(query=1),5,0),
    ("query too long raw", change(query="a"*129),5,0),
    ("query too long UTF-8", change(query="é"*65),5,0),
    ("more than eight terms", change(query="a b c d e f g h i"),5,0),
    ("query tab", change(query="a\tb"),5,0),
    ("query C1 control", change(query="a\u0085b"),5,0),
    ("bad item object", change(items=[1]),6,1),
    ("extra item field", change(items=[{"id":1,"title":"a","extra":0}]),6,1),
    ("missing title", change(items=[{"id":1}]),6,1),
    ("ID zero", change(items=[item(0,"a")]),7,1),
    ("ID too large", change(items=[item(2147483648,"a")]),7,1),
    ("ID string", change(items=[item("1","a")]),7,1),
    ("fractional ID", change(items=[item(1.5,"a")]),7,1),
    ("ID boolean", change(items=[item(True,"a")]),7,1),
    ("empty title", change(items=[item(1,"")]),8,1),
    ("title wrong type", change(items=[item(1,None)]),8,1),
    ("title raw byte limit", change(items=[item(1,"a"*257)]),8,1),
    ("title UTF-8 byte limit", change(items=[item(1,"é"*129)]),8,1),
    ("title escaped LF", change(items=[item(1,"a\nb")]),8,1),
    ("title DEL", change(items=[item(1,"a\x7fb")]),8,1),
    ("nonmatching malformed title not skipped", change(items=[item(1,"a"),item(2,"x\u0085")]),8,2),
    ("duplicate matching ID", change(items=[item(1,"a"),item(1,"a")] ),9,2),
    ("duplicate nonmatching ID", change(items=[item(1,"z"),item(1,"x")] ),9,2),
    ("257-item cap", change(items=[item(i+1,"a") for i in range(257)]),11,257),
]
for label, data, code, index in invalid:
    bad(label, data, code, index)
print(f"PASS: {len(valid)+4} valid reports and {len(invalid)} precise refusals on {backend}; exact bytes, no partial stdout.")
