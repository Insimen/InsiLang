# Writing web data

Compile [io.insi](io.insi), [utf8.insi](utf8.insi), [web.insi](web.insi)
and your program together, in that order, with the native compiler.
Each writer accepts a byte offset in the output buffer and a `[byte]`
view. It returns the offset immediately after the bytes written.
Use that offset for the next writer or return it from `main`.
No writer adds a newline.

| Writer | Contract | Maximum bytes for an input of size n |
| --- | --- | --- |
| `write_html(index, source)` | Validate UTF-8, reject NUL and escape `&`, `<`, `>`, `"` and `'` as `&amp;`, `&lt;`, `&gt;`, `&quot;` and `&#39;`. | 6n |
| `write_json_string(index, source)` | Validate UTF-8 and write a quoted JSON string. Escape quotation marks and backslashes. Write each control byte from 0 through 31 as `\u00XX`. | 6n + 2 |
| `write_url_component(index, source)` | Accept arbitrary bytes. Preserve ASCII letters, digits and `-._~`. Percent-encode every other byte using uppercase hex. Space becomes `%20`, plus becomes `%2B`. | 3n |

Use the HTML writer only for plain text inside an HTML element.
Attributes, URLs, scripts, styles and markup require their own handling.
Use the JSON writer for a JSON value served as JSON. It leaves `<` and
`>` intact and is unsuitable for inline scripts. Encode each URL component
once before joining components with delimiters. These functions only
write bytes. The host supplies any HTTP headers or network transport.

## Example

```insi
fn main(n)
    let data = bytes(0, n)
    let html = write_html(0, data)
    let json = write_json_string(write_lf(html), data)
    let url = write_url_component(write_lf(json), data)
    write_lf(url)
```

The UTF-8 input `Rock & café` without a final newline produces three lines.

```text
Rock &amp; café
"Rock & café"
Rock%20%26%20caf%C3%A9
```

Empty input produces an empty HTML fragment, `""` in JSON and an empty
URL component. The native runtime accepts up to 65,536 input bytes and
buffers up to 1 MiB of output. The writers split the input into ranges
of at most 256 bytes per fold, preserving the original byte order.
Validation covers the entire text before the split. Invalid text, NUL
in HTML or an out-of-range write aborts the program before stdout is
published.
