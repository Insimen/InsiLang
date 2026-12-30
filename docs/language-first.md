# InsiLang: proposed numeric syntax

This is the proposed language specification. The separate
[Linux x86-64 starter](../bootstrap/README.md) implements only a bounded
integer-lane dot expression and one dot-result binding with a simple
two-arm conditional. The same starter has a separate
[bootstrap-only model input](../examples/support_queue/README.md) for
independent integer vectors and runs separate
[bootstrap-only byte and span rules](../bootstrap/lexer/README.md) written
in InsiLang. The broader requirements below do not describe an available
compiler or VM.

## Programs and types

The simplest program is one expression, such as `dot([1, 2], [3, 4])`.
Use one statement per line. Write optional `let name = expression` lines
before the final expression or conditional. There are no semicolons,
braces, or `end` markers. Use `()` for calls and grouping and `[]` for
array literals. Lines can use LF or CRLF; the last line may omit its newline.

### Indented conditionals

Write `if condition` on its own line. Indent its result by four spaces.
Align `else` with `if`, then indent the other result by four spaces. A
nested conditional adds four more spaces. Top-level lines have no
indentation. Each branch has one result, which can itself be a conditional.
Tabs are not allowed for indentation. Blank lines and `//` comments do not
change indentation. Every `if` requires an `else`. Only the selected branch
is evaluated.

```text
program     := binding* result EOF
binding     := 'let' name '=' expression NEWLINE
result      := expression NEWLINE | conditional
conditional := 'if' expression NEWLINE INDENT result DEDENT
               'else' NEWLINE INDENT result DEDENT
```

Here `expression` is a single-line expression. An omitted final newline is
treated as a newline; remaining indentation closes at end of input.

Names use ASCII letters or underscores, with digits allowed after the first
character. Local bindings are immutable. Conditions are Boolean. Quoted
text is UTF-8 and excludes control characters. Numeric operations expose no
external resources. The final result is an integer, float, Boolean, or
text. Vectors and matrices are intermediate values.

- `i64`: signed decimal integer with an error on overflow. Division
  truncates toward zero and division by zero is always an error. Use
  `i64` for indexing; it does not convert implicitly to `f32`. The separate
  [source evaluator](../bootstrap/evaluator/README.md) verifies checked
  `i64` division, including overflow for the minimum value divided by −1.
- `f32`: decimal with a fractional part or exponent, such as `0.5` or
  `1e-3`. Arithmetic takes two scalars of the same type. See below for whole-number
  literals in ordered comparisons. Reject infinity and NaN. Normalize signed zero to zero. Addition,
  subtraction, multiplication, and division use an `f64` intermediate,
  then round once to `f32`. A magnitude above the finite `f32` maximum,
  or division by zero, is an error. Small results may be subnormal or round
  to zero.
- Vectors such as `[1, 2]` or `[0.75, -0.5, 0.25]`, and matrices such as
  `[[0.5, -0.25], [-0.5, 0.25]]`, contain only `f32` in the initial
  design. Vectors and matrices are nonempty; matrices are rectangular
  with nonzero row and column counts. They are not general-purpose lists.
  Store each array in one contiguous block, four bytes per element.
  Matrices are row-major. No broadcasting, ragged tensors, implicit scalar
  conversions, pointers, or hidden copies.
- Determine array shapes at compile time from literals or operation
  results. Every branch must be valid. An array value used across branches
  must have the same type and shape in each branch. Reject unknown
  dimensions until there is a typed input contract.

### Whole numbers in arrays and ordered comparisons

In vector and matrix literals, a signed decimal integer is parsed as
`i64` and stored as `f32` only if exactly representable. In an ordered
comparison (`<`, `<=`, `>`, `>=`) between a float32 expression and one
bare integer literal, use the same exact rule for the literal. For
example, `if score > 10` is valid when `score` is float32. Check this at
compile time. For a nonzero magnitude of
bit length `k`, either `k <= 24` or the magnitude must be a multiple of
`2^(k-24)`. Zero is always exact. Compute the magnitude safely for the
minimum `i64` value.

For example, `16777216` and `16777218` are exact, but reject `16777217`
with a diagnostic pointing to the literal. Literals with a fraction or
exponent, such as `1.0` or `1e-3`, still parse directly as `f32` using
IEEE 754 round-to-nearest, ties-to-even. These literal rules do not coerce
variables, general integer expressions, equality comparisons, or `at`
indices. `dot([1], [2]) + 1` still has a type mismatch; adding `1.0` is valid.

Proposed expression extensions:

```text
float       := digits ('.' digits [exponent] | exponent)
exponent    := ('e' | 'E') ['+' | '-'] digits
integer     := digits
lane        := ['-'] (integer | float)
vector      := '[' lane (',' lane)* ']'
matrix      := '[' vector (',' vector)* ']'
numericCall := 'dot' '(' expression ',' expression ')'
             | 'matvec' '(' expression ',' expression ')'
             | 'at' '(' expression ',' expression ')'
```

## Initial operations

| Operation | Input | Output |
| --- | --- | --- |
| `dot(a,b)` | Two same-length `f32` vectors | One `f32` |
| `matvec(m,x)` | An `r×c` matrix and a length-`c` vector | A length-`r` `f32` vector |
| `at(x,i)` | A vector and a zero-based `i64` index | One `f32` |

`dot` computes each product as `f64`, sums in input order with Neumaier
compensation, and rounds the result to `f32` once. `matvec` applies the
same rule to each row. The aim is to keep small terms from being lost
when large terms cancel, not to guarantee exact results. Preserve the
operation order without fusing steps in ways that change rounding.
Out-of-range results, invalid arguments, negative or out-of-range indices,
and mismatched lengths are errors. Do not return partial results.

## After the initial operations are verified

Add normalization, then consider `softmax` that subtracts the largest
logit before exponentiation. `softmax` is not promised syntax yet. Test
with large and nearly equal logits, empty vectors, and a higher-precision
reference. Do not promise bit-identical cross-platform results until the
exponential function and rounding rules are defined and tested.
Quantization, SIMD, automatic differentiation, and GPU execution are
outside the initial design.
