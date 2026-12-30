# Portable HTTP resources

Use [rest.insi](rest.insi) on top of the [basic HTTP library](README.md)
to parse headers, authorize requests and handle resource versions. The
optional parser adds PUT, PATCH, DELETE and OPTIONS. The existing
`http_parse` entry still accepts only GET, HEAD and POST. No operation
requires a heap, a garbage collector or a network service.

## Compose an application

Use these files in order, then add one entry point. The REST program
supplies its own `main`. The example below assumes a trusted host puts
the length of a service token in slot 512 and one byte per slot from
513 before invoking the handler. It rejects every request if the key
is missing. Never pass a server credential in the request body or URL.

```insi
fn main(n)
    let status = rest_parse(n)
    if status == 0
        0
    else
        if status != 200
            rest_problem(status)
        else
            if rest_bearer_slots(513,get(512)) == 0
                rest_problem(401)
            else
                let verbs = rest_methods(3)
                if get(65520) > 2
                    rest_problem(405)
                else
                    if rest_route("/items/:id") * (rest_id(1,1000000) > 0)
                        http_finish(write_int(rest_begin(200,1,0),rest_id(1,1000000)))
                    else
                        rest_problem(404)
```

To exercise all seven methods with a **public test token**, use the
[stateless test fixture](../../compiler/server/tests/web-rest.insi).
The test simulates a resource at revision 7 and persists no writes.
From the repository root with a [verified Linux compiler](../../compiler/seeds/README.md)
at `$ic`, use Bash.

```sh
work=$(mktemp -d)
cat stdlib/native/{io,utf8,web}.insi stdlib/web/{views,request,response,rest}.insi \
    compiler/server/tests/web-rest.insi | "$ic" > "$work/test"
chmod 700 "$work/test"
printf '%s\r\n' 'GET /teams/core/notes/2 HTTP/1.1' 'Host: example.test' \
    'Authorization: Bearer fixture-only-0123456789' '' | "$work/test"
```

Only `native/io.insi` and the four web modules are required for the REST
functions. The fixture also validates UTF-8 and writes JSON strings.
Do not expose the test program as a service.

## Request API

`rest_parse(n)` returns 200 for a complete request. Return
`rest_problem(status)` for errors. A transport receiving a partial body
can set slot 65535 to 1 for loopback or 2 for a host with external
authority checks. A result of zero then asks for the total bytes in
slot 65534. Only invoke routes after a complete parse. The HTTP subset
accepts one message of up to 65,536 bytes. Slot 65520 stores the method.

| Method | Code | Allow bit | Body |
| --- | ---: | ---: | --- |
| GET | 1 | 1 | None |
| HEAD | 2 | 2 | None |
| POST | 3 | 4 | Requires Content-Length |
| PUT | 4 | 8 | Requires Content-Length |
| PATCH | 5 | 16 | Requires Content-Length |
| DELETE | 6 | 32 | None |
| OPTIONS | 7 | 64 | None |

- `rest_field(name)` returns a positive location, 0 for missing or −1
  for duplicate fields. Names are ASCII case insensitive. `rest_header(name)`
  returns a trimmed view or an empty view for missing, duplicate or
  empty fields. Lookups scan the bounded, validated header section.
- `rest_route("/teams/:team/notes/:id")` compares literal components exactly
  and matches colon-prefixed placeholders against 1–256 ASCII letters,
  digits, hyphens or underscores. At most 32 components are allowed.
  No percent decoding, slash merging or dot-segment normalization occurs.
  Use `rest_part(i)` for a raw component by zero-based position.
  `rest_key(i,max)` returns a validated slug or an empty view.
  `rest_id(i,max)` returns a positive canonical integer or −1.
- `rest_bearer(key)` accepts a host-provided view.
  `rest_bearer_slots(base,length)` reads scalar slots instead. Both require
  exactly one Authorization header, a case-insensitive Bearer scheme and
  one space. Tokens contain 16–256 ASCII letters, digits or `-._~+/`.
  Comparisons visit every byte for equal lengths. Use high-entropy random
  keys, rotate them, restrict access by resource and require HTTPS.
  This comparison has no formal constant-time guarantee.
- `rest_match(0)` reads If-Match and `rest_match(1)` reads If-None-Match.
  One strong quoted canonical positive decimal tag returns its value.
  Other results are 0 for absent, −1 for invalid or duplicated and −2
  for a single asterisk. Lists and weak tags are outside this subset.

## Conditional writes and replies

Call `rest_check(method,revision)` on the current resource version, with
zero for a missing record. Return 400 for malformed conditions including
both fields together, 412 for failed checks, 304 on a matching negative
condition for GET or HEAD and 428 for unconditional PUT, PATCH or DELETE.
The result is 200 when these checks permit processing. Use
`If-None-Match: *` for create-only requests and `If-Match: "7"` to replace
revision 7. If policy requires a specific matching version, additionally
require `rest_match(0) > 0`. Apply the check and write in one transaction.
Every changed representation must receive a distinct version, including
after deleting and recreating the same key.

Set `rest_methods(mask)` before sending a 405 or a successful OPTIONS
response. Combine the supported bits by addition. `rest_begin(status,kind,revision)`
returns the body offset for the same media kinds as `http_begin`.
Finish with `http_finish(end)` to fill Content-Length and suppress a HEAD
body. Positive revisions emit a quoted ETag. Zero omits it.
`rest_empty(status,revision)` emits a complete 204 or 304 response with
neither body nor Content-Length.

`rest_problem(status)` formats a plain error and emits a Bearer challenge
for 401 or Retry-After for 429 and 503. Additional statuses beyond the
basic module are 201, 202, 204, 304, 401, 403, 409, 412, 415, 422, 428,
429 and 503. All responses close the connection and disable storage by
caches. All dynamic headers derive from checked numeric fields or fixed
strings.
