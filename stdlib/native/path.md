# Path components

[Path source](path.insi) finds a basename or extension in a byte view.
The module stands alone. Every offset is zero-based relative to that
view. Both ranges end just before `len(source)`. An offset equal to
the length indicates an empty range.

| Call | Result |
| --- | --- |
| `path_basename_start(source)` | Position after the final slash or backslash, or zero without a separator |
| `path_extension_start(source)` | Position after the final dot that follows a non-dot byte in the basename, or the length if absent |
| `write_basename(index, source)` | Copy the basename to the output buffer and return the next free index |
| `write_extension(index, source)` | Copy the extension without its dot and return the next free index |

An empty input, root or trailing separator gives an empty basename.
Leading dots do not introduce an extension. A trailing dot makes the
extension empty, even when another dot appears earlier. All four
functions reject a NUL anywhere in the view, including in directories.

| Input | Basename | Extension |
| --- | --- | --- |
| `/src/archive.tar.gz` | `archive.tar.gz` | `gz` |
| `C:\src\report.CSV` | `report.CSV` | `CSV` |
| `v1.2/.profile` | `.profile` | empty |
| `~/.config.ini` | `.config.ini` | `ini` |
| `../` | empty | empty |

These are lexical helpers. They treat both separators alike on every
platform. A backslash can be a literal character on a POSIX filesystem,
so use these helpers only where the mixed convention is intended. Drive
prefixes, colons, query strings, dot components and Unicode bytes receive
no special processing. The functions preserve case and bytes. They never
access the filesystem, normalize a path, verify that a path stays inside
a directory or establish a file's type.

Each offset lookup scans the input once, without copying its contents.
For a view of standard input starting at byte zero, use the offset to
create another zero-copy view.

```insi
fn main(n)
    let data = bytes(0, n)
    let start = path_extension_start(data)
    let extension = bytes(start, n - start)
    if len(extension) == 0
        0
    else
        let first = send(0, at(extension, 0))
        1
```

The writers check the output range, then send the selected bytes directly
without a terminator. For an empty field a valid index stays unchanged.
Scans and writes use folds over at most 256 bytes at a time with up to
eight levels of range splitting for 65,536 bytes. They require no
global scratch slots or temporary vectors.

## Reproduce the checks

From the repository root with a verified Linux x86-64 compiler in
`./insic`, build the [path test](../../compiler/tests/path.insi).
The test runs built-in checks with empty input. For other inputs it
writes two lines containing the basename and extension.

```sh
cat stdlib/native/path.insi compiler/tests/path.insi | ./insic > check-path
chmod 700 check-path
./check-path < /dev/null
printf '%s' 'C:\src/v1.2\read.me' | ./check-path
```

Expect `archive.tar.gz` and `gz`, then `read.me` and `me`.
The following invocation must return status 2 and leave standard
output empty.

```sh
printf 'bad\000/ok.txt' | ./check-path
```
