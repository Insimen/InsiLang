# Insimen public service directory

Serve web pages and a JSON API from the same [three sample service
records](services.insi). The read-only handler shows how to develop one site feature
apart from the rest of a website. It does not discover live services, read user
records, use credentials, make external calls, or connect to production.

## Start on Linux

From the repository root, choose an unused local port and a **new** output directory on an executable filesystem:

```sh
bash examples/web/insimen/build.sh ./directory-build 38571
./directory-build/server
```

Open `http://127.0.0.1:38571/services` in your browser. The native listener binds only to loopback. Stop it with Ctrl+C. The build verifies the architecture-matched compiler seed and checks the catalogue before creating the handler and listener. It requires Bash, GNU coreutils and Linux x86-64 or ARM64. Only Linux x86-64 was exercised for this change; there is no package download, JavaScript bundle, interpreter or database requirement at runtime.

| Resource | Browser | JSON |
| --- | --- | --- |
| First page | `/services` | `/api/services` |
| Numbered page | `/services/page/2` | `/api/services/page/2` |
| One entry | `/services/books` | `/api/services/books` |

The page example lists two entries at a time, in source order. JSON lists expose `page`, `pages`, `total` and `items`. Each item is `{slug, title, description}`; a detail resource returns one such object. The HTML name, detail text and navigation are derived from those same records. HTML and JSON are escaped by their own format-specific encoders. Query parameters do not choose rows or page numbers.

GET and HEAD work for each known resource; HEAD returns the same length as GET with no body. OPTIONS returns 204 with the allowed methods; other recognized methods on a known resource return 405. Unknown slugs, missing pages and noncanonical page numbers return 404. Errors are plain text for both representations. All response types inherit the existing no-store policy.

## Reuse the framework module

The application implements four functions: `directory_heading(0)`, `directory_count(0)`, `directory_page_size(0)` and `directory_field(row, column)`. Rows are zero-based. Columns 0, 1 and 2 return immutable text views for the slug, title and description. Keep their output stable throughout an invocation. To add a service, update [services.insi](services.insi) and increment its count. The HTML and API clients do not need separate route or template edits.

After the HTTP parser succeeds, [app.insi](app.insi) calls `directory_route(method)` in the optional [standard module](../../../stdlib/web/directory.insi). Applications with other routes should select this handler only for their directory namespace. No other standard modules are changed.

The build preflight calls `directory_check(0)` on the entire catalogue. It rejects duplicate slugs, empty titles, invalid fields, counts outside 0–128 and page sizes outside 1–16. Slugs are 1–64 ASCII letters, digits, hyphens or underscores; heading/title/description use the existing 1,024-byte UTF-8 page-text limit. Empty catalogues have one empty page. Detail lookup is linear in the record count; the bounded duplicate scan happens at build time. Data is compiled in; editing it requires a rebuild. This is not a search engine or a CMS.

## Verify

Stop the running server first, then run from the repository root (Bash, core utilities and local HTTP client `curl` are test adapters):

```sh
bash examples/web/insimen/build.sh --verify ./directory-build 38571
bash examples/web/insimen/build.sh --verify-data ./directory-build/insic-linux-x64
```

Use `insic-arm64` for the second command on Linux ARM64. The HTTP test launches and stops the built server. It checks list pagination, detail parity, entity escaping, content type and length, HEAD, OPTIONS, unknown resources and read-only methods over loopback. The [HTTP snapshots](fixtures/http.cases) preserve all 64 verified exchanges, including complete response bytes, header fields and status; they were frozen after the independent semantic assertions passed. The [data preflight fixtures](fixtures/preflight/) are InsiLang source configurations with fixed expected outcomes. They preserve all 13 positive and negative compiler preflights and 2 empty representations. The data test can also replay on WASI with `--verify-data "$WASI_RUNNER" "$INSIC_WASM"`. No Python interpreter is required.

There is intentionally no login, payment flow, database synchronisation, public bind, production routing or cutover. Before integration, choose approved catalogue copy and an authoritative data source, review proxy limits and public routing, and test the actual supported environments.
