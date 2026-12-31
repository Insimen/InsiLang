# Fieldwork gear library

This standalone equipment catalog uses the same native directory as the service
catalog. InsiLang handles routes, forms, page output, and price calculations. The four
entries and USD rates are fixtures. The example needs no browser JavaScript, Python
server, package install, or Insimen account.

On Linux x86-64 or ARM64 with Bash and GNU coreutils:

```sh
bash examples/web/gear-library/build.sh ./gear-build 38572
./gear-build/server
```

Open `http://127.0.0.1:38572/estimate`, choose equipment and enter 1–30 days.
`/gear` lists the catalogue. Stop the server with Ctrl+C. To verify a build
without leaving a listener running:

```sh
bash examples/web/gear-library/build.sh --verify ./gear-build 38572
```

The loopback verification adapter uses `curl`, Bash and core utilities to
replay [424 fixed HTTP exchanges](fixtures/http.cases); it stops the
listener afterward. The fixtures preserve full body bytes, response header
values and status codes after the independent semantic catalogue and pricing
assertions passed, including all 120 item/day combinations. They contain data,
not a Python test driver.

## App contract

* `directory_at(method, "gear")` serves `/gear` and `/api/gear`, including
  item detail and numbered pages. Use a single ASCII slug as the mount; the
  segment `api` is reserved. The original `directory_route(method)` alias
  still serves `/services`. This is one model per linked directory, not a
  multi-model router.
* `pair_check("item", "days")` accepts exactly two nonempty, named fields in
  either order, at most 256 query bytes. It returns 0 or 400. Fetch raw values
  with `pair_value` only after success; the caller validates value grammars.
  This **is not** a general URL decoder or a JSON/form-body parser.
* `GET /api/estimate?item=tripod&days=3` returns
  `{"item":"tripod","days":3,"daily_cents":425,"total_cents":1275,"currency":"USD"}`.
  Unknown item: 404. Invalid fields, repeated keys or length, noncanonical
  day number, zero or more than 30: 400. GET/HEAD/OPTIONS only. Whole cents
  avoid floating-point money rounding. The build checks rates and page sizes.
* The directory preflight budgets a conservative worst case of six output
  bytes per source byte plus headers, shell and row framing. Split long
  records over smaller pages if the 64 KiB response budget rejects them.

## Before serving real users

This is a loopback demonstration, not a booking or payment system. No writes,
user identity, availability tracking, durable database, tax/pricing guarantees
or external services. Do not expose the development listener as a public
server. Separately qualify the production adapter, TLS termination, resource
and concurrency limits, observability and cross-platform deployment. A system
that accepts actual reservations also needs durable transactions and
authorization. This example alone does not qualify an entire platform.
