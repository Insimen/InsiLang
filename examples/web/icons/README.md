# Native icon example

Build a local HTTP demo that serves one bundled Search SVG. The [verified
inputs](../../../stdlib/icons/evidence/insilang-toolchain.tsv) come from InsiLang’s
seed compiler and native web linker. They stay in the toolchain. The demo uses the
native web ABI and `stdlib/native/io.insi`.

```sh
set -euo pipefail
repo=/absolute/path/to/InsiLang
work="$(mktemp -d)"
test "$(uname -sm)" = "Linux x86_64"
seed=insic-linux-x64
tr -d '[:space:]' < "$repo/compiler/seeds/$seed.hex" | tr a-f A-F | basenc --base16 --decode > "$work/$seed"
grep -F "  $seed" "$repo/compiler/seeds/SHA256SUMS" | (cd "$work" && sha256sum --check)
chmod u+x "$work/$seed"
cat "$repo"/stdlib/native/{io,binary}.insi "$repo"/stdlib/web/views.insi "$repo"/compiler/web/linux.insi \
 | "$work/$seed" > "$work/link"
chmod u+x "$work/link"
for target in example tests; do
  port=38842
  test "$target" != tests || port=38843
  entry=app
  test "$target" != tests || entry=check
  cat "$repo"/stdlib/native/{io,utf8,web}.insi "$repo"/stdlib/web/{views,request,response,query}.insi "$repo"/stdlib/icons/icons.insi "$repo"/examples/web/icons/"$entry".insi \
   | "$work/$seed" > "$work/handler"
  { printf '%s\n' "$port"; cat "$work/handler"; } | "$work/link" > "$work/$target"
  chmod u+x "$work/$target"
done
```

Run "$work/example" or "$work/tests"; the latter serves the native
test responses on port 38843. [asset counts](../../../stdlib/icons/evidence/counts.json) records the actual
geometry counts, and [QA results](../../../stdlib/icons/evidence/qa.json) records the tested cases and
browser widths. Native execution was verified on Linux x86-64 and the
UI was checked in Chromium, not all browser and mobile runtimes.

Open http://127.0.0.1:38842/ for the example. This is not a production asset server.
