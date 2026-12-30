# HTML page components

Use these optional, stateless [page writers](pages.insi) to build a
server-rendered page in plain InsiLang. See the [working handbook](../../examples/web/pages/README.md).
Combine `stdlib/native/{io,utf8,web}.insi`, then `pages.insi`.
For HTTP, also include the appropriate [request and response modules](README.md).
No database, HTTP library or external renderer is required by the writers themselves.

```insi
fn about_page(pos)
    let head = page_open(pos, "About")
    let body = page_paragraph(head, "A small handbook for our team.")
    page_close(page_link(body, "/", "Back to the guide"))
```

| Writer | Contract |
| --- | --- |
| `page_open(pos, title)` | Write a doctype, English language, UTF-8 and viewport metadata, title and one main heading, with fixed responsive text and link focus styles. Title must be nonempty. |
| `page_open_plain(pos, title)` | Same HTML shell without the inline stylesheet. The output matches the earlier unstyled shell; use this when the host supplies its own stylesheet or disallows inline CSS. |
| `page_paragraph(pos, value)` | Write a paragraph. Empty text is allowed. |
| `page_link(pos, path, label)` | Write one anchor to a validated local path. Label must be nonempty. |
| `page_text(pos, value)` | Write escaped element text only; never raw HTML, script, CSS or attribute content. |
| `page_close(pos)` | Close the main, body and document. |

The default shell wraps a continuous word only when it cannot fit on a line,
without hiding overflow or truncating text. Keyboard focus on a link inside `<main>`
has a visible outline; the native link behavior, tab order and hover are
unchanged. No client-side JavaScript, web fonts or external CSS are added.

Each writer returns the next output index. Start at `0` for a plain
document, or at `http_begin(200, 2)` when generating an HTTP response.
Pass the final position to `http_finish` for HTTP; this includes the
correct content length for HEAD without sending a response body.
Every write is subject to the target's output capacity (1 MiB on the
portable runtime); an unlimited number of components is not promised.

`page_text_ok(value)` accepts at most 1,024 bytes of well-formed UTF-8
without NUL. `page_path_ok(path)` accepts `/` or up to 240 bytes in
the form `/segment[/segment...]`. Segments contain only ASCII letters,
digits, underscores or hyphens. Empty segments, trailing separators
(except at root), dots, percent escapes, queries, fragments and external
URLs are not supported. A valid path is not proof of route existence
or authorization; the application must check both when appropriate.

These predicates allow a handler to turn invalid external data into a
recoverable 400 before starting the response. Invalid component input
otherwise fails the invocation instead of generating a fallback link
or malformed markup. Compose with HTML literals at trusted call sites;
never concatenate request data as markup or URLs.
