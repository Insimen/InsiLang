# HTML inspection and selector queries

The native document reader indexes untrusted UTF-8 HTML without executing
scripts, loading subresources or contacting a network. It exposes a tree,
text, attributes and link candidates. Use it for read-only application
views, document search, extraction and navigation planning. It implements
a bounded HTML subset. It provides no CSS layout, JavaScript, interactive
forms, storage policies or pixel rendering.

## Build and inspect

Run in Bash at the repository root. Set `ic` to a [verified Linux
compiler](../../compiler/seeds/README.md) for the current architecture.
The two applications also compile for [the other portable targets](../../compiler/targets/README.md).

```sh
set -euo pipefail
work=$(mktemp -d)
cat stdlib/native/{io,utf8}.insi stdlib/web/views.insi \
    stdlib/browser/{html,tree}.insi > "$work/tree.insi"
cat "$work/tree.insi" examples/browser/inspect.insi | "$ic" > "$work/inspect"
cat "$work/tree.insi" stdlib/browser/select.insi examples/browser/query.insi |
    "$ic" > "$work/query"
chmod 700 "$work/inspect" "$work/query"
"$work/inspect" < compiler/tests/browser-html.txt
{ printf 'body .page > p > a.news[href]\n'; cat compiler/tests/browser-html.txt; } |
    "$work/query"
```

The [inspection program](../../examples/browser/inspect.insi) emits the
first title, normalized document text and at most 256 link destinations
and labels. The [query program](../../examples/browser/query.insi) reads
a selector line, then the document. For this fixture the query prints
`link icon`. It prints one line per match and rejects more than 256
matches. Both commands produce diagnostic text. Do not interpret their
output as HTML, executable commands or an authenticated destination.

## Tree and source views

[html.insi](html.insi) builds a preorder index of original byte ranges.
Use `html_parse(start,count)` with absolute byte offsets into the current
input. A prefix, such as a source URL, can remain outside that range.
The document node has ID 1. Node IDs and attribute views refer to one
parse only. A new parse replaces the previous index.

| Call | Result |
| --- | --- |
| `html_count(0)` | Number of nodes, including the document |
| `html_kind(id)` | 0 for document, 1 for element, 2 for text |
| `html_name(id)` | Original tag name or an empty view |
| `html_parent(id)`, `html_first(id)`, `html_next(id)` | Parent, first child or next sibling, or 0 if absent |
| `html_last(id)` | Inclusive last descendant in document order, or the node itself |
| `html_has(id,name)` | Whether the attribute is present, including empty and boolean values |
| `html_attr(id,name)` | First raw value as an input view, or an empty view if missing |
| `html_attr_start(id,name)` | Absolute value offset, or −1 if missing |

The tokenizer handles quoted and unquoted attributes, comments,
declarations, void elements and common optional closing tags such as
adjacent list items and paragraphs. Mismatched end tags pop through the
nearest matching ancestor. Unknown closings are ignored. Open elements
close at the end of the input. The reader treats script, style, title,
textarea, iframe, noframes and noembed contents as text up to the
matching close. It performs no HTML5 table repair, namespace handling,
automatic element insertion or browser-specific malformed markup recovery.

## Text and navigation

[tree.insi](tree.insi) provides the following operations.

- `html_text(pos,node)` writes normalized text from the subtree and
  returns the next output index. Inline boundaries preserve spaces as
  written. Runs of whitespace and block boundaries become a single
  space. Images and image-map areas contribute their alt values.
- `html_visible(id)` checks structural visibility. The reader skips
  hidden subtrees, head, title, script, style, template and embedded
  raw content. Select a title directly to extract its text. CSS,
  accessibility attributes and external resources are outside this check.
- `html_write_attr(pos,node,name)` decodes character references into the
  output. References require a semicolon. Supported names are amp, lt,
  gt, quot, apos, nbsp, copy, reg, ndash, mdash, hellip, laquo, raquo
  and euro. Decimal and hexadecimal numeric references become UTF-8.
  Invalid Unicode scalar values become U+FFFD. Unknown references stay
  literal. Writers replace non-whitespace ASCII controls and DEL.
- `html_link(after)` returns the next structurally visible `a` or `area`
  with an href, starting at 0. A result of 0 ends enumeration.
  The value can contain an unsafe scheme, controls, encoded characters
  or an external origin. Apply a separate scheme and origin policy
  before any network request. The [link manifest](../../examples/browser/links.insi)
  uses the [HTTPS URL resolver](url.insi) and skips ambiguous values.

This reader does not sanitize HTML. Escape text for the actual output
context. Preserve the original source when byte-for-byte comparisons or
lossless extraction are required.

## Selectors

Call `html_select(root,after,selector)` to find the next matching element
strictly below a root. Start with `after = 0`, then pass the last returned
node until the function returns 0. The selector accepts a compound of
at most 128 bytes, with an optional tag name or `*` and any combination of
`#id`, `.class`, `[name]` and `[name=value]`. Tag and attribute names are
ASCII case insensitive. Class words, IDs and attribute values compare
raw bytes with case preserved. Equality selectors require nonempty
unquoted values. No CSS escapes, pseudo-classes or grouping are supported.

[select.insi](select.insi) adds descendant and direct-child combinators.
Use `html_query(root,start,count)` to compile a selector in the input and
obtain its first match, followed by `html_query_next(0)` until 0. Only one
iterator is active. The selector can have 1–16 components in 1,024 bytes.
The implementation tracks two bits per component per open ancestor.
Each element is visited once without backtracking. Selectors can match
elements in structurally hidden subtrees. Text extraction and navigation
apply their own visibility checks.

## Bounds and measurements

- Portable commands read at most 65,536 bytes total and write at most
  1 MiB. In a server build the document range is capped at 1 MiB within
  the first GiB of input. Processing is also subject to the compiler's
  call and stack limits. Invalid UTF-8, NUL, excessive depth or exhausted
  scratch fail the command. Limit nesting to 128 elements and each tag
  to 128 attribute fields.
- Slots 8192–65535 are reserved for HTML. The index occupies eight
  metadata words, four words per node and two per attribute. The sum
  must fit in 57,344 words. The optional chain iterator needs 330 spare
  words. An eight-byte word stores offsets or metadata. The reader
  allocates no integer vectors or additional copies of document text.
- In a Linux x64 build the inspector occupied 30,680 bytes, or 28,717
  bytes after [pruning unused functions](../../compiler/tools/README.md).
  The query command occupied 34,131 bytes. The corresponding untrimmed
  WASI modules occupied 16,080 and 17,560 bytes. A local Linux x64
  inspector run reported peak RSS of 128 KiB on 65,536 plain digits
  and 256 KiB on 1,300 linked paragraphs totaling 57,393 bytes. These
  measurements vary by machine, document structure and output length.

The [HTML workflow](../../.github/workflows/browser.yml) tests tree
reuse, source bounds, hidden content, selectors, entities, mixed-case
tags, malformed inputs, capacity checks and output equivalence after
pruning on Linux x64 and ARM64.
