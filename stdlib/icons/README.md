# InsiLang Icons · Rounded

Pick individual SVGs for an InsiLang app. The optional pack includes an offline
catalog, downloadable icons, and a native `.insi` helper. The artwork comes from
**Google Material Symbols Rounded** under Apache 2.0. It does not use Apple SF
Symbols.

| What is counted | Count |
|---|---:|
| Public icon names | 4,304 |
| Distinct vector geometries in Regular Outline, ignoring aliases | 3,961 |
| Styles per name (4 weights × 2 fill settings) | 8 |
| Individual SVG files | 34,432 |
| Distinct path geometries across all styles, ignoring exact duplicates | 26,404 |

The styles are Light (300), Regular (400), Medium (500) and Semibold
(600), each in Outline and Filled. A few symbols have the same geometry
at some settings. All assets have a 24×24 viewBox. Optical size is 24
and grade is neutral. Exceptional geometry outside the safe viewport
was repositioned or scaled proportionally. Brand- and locale-specific
names in the upstream set do not imply affiliation.

## Pick and use only the icons required

1. Extract the [optional SVG archive](assets/svg-assets.zip), then open its `index.html` (no
   JavaScript, accounts, CDN, or internet). The alphabetic index covers
   every name. Each preview tile links to the matching standalone SVG.
2. Copy only the desired files from `icons/<variant>/<name>.svg` into
   your app's static directory. Preserve the relative URL structure if
   using the helper. Always copy `licenses/APACHE-2.0.txt` and
   `licenses/NOTICE.txt` into distributions containing the derived artwork.
3. Include [`icons.insi`](icons.insi) with your native InsiLang sources and use it
   from a normal function. It writes to the native output buffer and
   returns the updated cursor:

```text
let p = copy8(0, "<button type='button' aria-label='Search'>")
let q = insi_icon_img(p, "search", 400, 0, 24)
copy8(q, "</button>")
```

The parameters are output cursor, name, weight, filled (0 or 1), and
size in CSS pixels (12 to 96). Invalid style, size or name syntax leaves
the cursor unchanged. No remote URL or disk read is emitted. A name
with valid syntax may still be absent; use [name index](assets/index.tsv) to verify
existence at packaging time. The asset host should serve only files
you copied, with `Content-Type: image/svg+xml`. Do not generate SVG
markup from user input. Decorative icons are excluded from the
accessibility tree. Use a visible text label or an accessible control
name for an icon-only action.

SVGs use `currentColor`. External `img` resources do not inherit parent
text color: for a themed icon, inline a trusted static SVG or use it
as a same-origin CSS mask with an explicit accessible label on the
control. Verify contrast after choosing a color.


## Try the native example

The [HTTP example and regression harness](../../examples/web/icons/README.md)
compile with the InsiLang Linux x86-64 seed and native web linker. The
single-icon demo embeds only the selected Search SVG, not the catalog.
The full asset archive is approximately 26 MiB in Git. It is never read
by the compiler or required by the running application; copy only the
SVGs you choose.

See [asset counts](evidence/counts.json), [validation](evidence/qa.json)
and [toolchain inputs](evidence/insilang-toolchain.tsv).

Upstream: [Google Material Symbols](https://developers.google.com/fonts/docs/material_symbols)
at [the recorded revision](https://github.com/google/material-design-icons/tree/10ecc14790612ca8fd164e3f4ffe9c16fc50d5b7).
