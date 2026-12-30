# Reproduce the evaluator checks

Run from the repository root on Linux x86-64 with GNU coreutils. This
recipe materializes the [exact checked-in seed](linux-x86_64.hex),
checks its digest and executes the [classifier](classify.insi),
[scalar fixtures](checks.insi), [fuel fixture](work_budget.insi),
[scalar example](ramp.insi), [ASCII identifier tool](identifiers.insi), and
[typed byte fixtures](byte_checks.insi), [text fixtures](text_checks.insi),
[division fixtures](division_checks.insi), [fixed-point example](fixed_point.insi),
[dense-row source](dense_row.insi), the [two-stage score](adjusted_score.insi),
and a [deliberate source typo](diagnostic_typo.insi).
All data in the examples is synthetic.

```sh
(
    set -eu
    test "$(uname -s)" = Linux
    test "$(uname -m)" = x86_64
    qa=$(mktemp -d ./.insilang-qa.XXXXXXXX)
    trap 'rm -f -- "$qa/seed" "$qa/out" "$qa/err"; rmdir -- "$qa"' 0
    cd bootstrap/evaluator
    qa="../../$qa"
    tr 'a-f' 'A-F' < linux-x86_64.hex | basenc --base16 --decode > "$qa/seed"
    printf '%s  %s\n' '62a4291ea7968ea28c39c035b0aa02d1a18127126abc132722eeb96257dcecb7' "$qa/seed" | sha256sum --check --status
    chmod 700 "$qa/seed"

    invoke() {
        { cat "$1"; printf '%s\n' '%%' "$2"; } | "$qa/seed"
    }
    expect_line() {
        invoke "$1" "$2" > "$qa/out" 2> "$qa/err"
        printf '%s\n' "$3" | diff -u - "$qa/out"
        test ! -s "$qa/err"
    }
    expect_rejection() {
        if invoke "$1" "$2" > "$qa/out" 2> "$qa/err"; then
            return 1
        else
            test "$?" -eq 2
        fi
        test ! -s "$qa/out"
        printf '%s\n' "Invocation record 1: $3" | diff -u - "$qa/err"
    }

    expect_line ramp.insi 'ramp(10, 4)' '16'
    expect_line classify.insi 'weighted_total([1,8,-12],[18,3,0])' '42'
    expect_line classify.insi 'classify([1,8,-12],[18,3,0])' '1'
    expect_line classify.insi 'classify([1,8,-12],[-4,4,1])' '0'
    expect_line classify.insi 'classify([1,8,-12],[5,4,1])' '0'
    expect_line classify.insi 'classify([1,8,-12],[6,4,1])' '1'
    expect_line checks.insi 'greater(9223372036854775807,-9223372036854775808)' '1'
    expect_line checks.insi 'less(-9223372036854775808,9223372036854775807)' '1'
    expect_line checks.insi 'at_least(0,0)' '1'
    expect_line checks.insi 'at_most(-1,-2)' '0'
    expect_line checks.insi 'different(-1,0)' '1'
    expect_line checks.insi 'equal(-1,1)' '0'
    expect_line checks.insi 'increment(-9223372036854775808)' '-9223372036854775807'
    expect_line checks.insi 'read_lane([-4096,4096],1)' '4096'

    expect_rejection classify.insi 'classify([1],[2,3])' 'Weights and features must have the same length.'
    expect_rejection classify.insi 'classify([1,2],[3])' 'Weights and features must have the same length.'
    expect_rejection classify.insi 'classify([4096,1],[4096,1])' 'Score exceeds the exact starter range.'
    expect_rejection classify.insi 'classify([4096,1],[-4096,-1])' 'Score exceeds the exact starter range.'
    expect_rejection checks.insi 'increment(9223372036854775807)' 'Integer outside signed 64-bit range.'
    expect_rejection checks.insi 'read_lane([1],-1)' 'Array index is out of range.'
    expect_rejection checks.insi 'read_lane([1],1)' 'Array index is out of range.'
    expect_rejection checks.insi 'read_lane([4097],0)' 'Array lane is outside -4096 to 4096.'
    { cat classify.insi
      printf '%s\n' '%%' 'classify([1,8,-12],[18,3,0])' 'classify([1,8,-12],[-4,4,1])' 'weighted_total([1,8,-12],[6,4,1])'
    } | "$qa/seed" > "$qa/out" 2> "$qa/err"
    printf '%s\n' 1 0 26 | diff -u - "$qa/out"
    test ! -s "$qa/err"

    if { cat classify.insi
         printf '%s\n' '%%' 'classify([1,8,-12],[18,3,0])' 'classify([1],[2,3])'
       } | "$qa/seed" > "$qa/out" 2> "$qa/err"; then
        exit 1
    else
        test "$?" -eq 2
    fi
    test ! -s "$qa/out"
    printf '%s\n' 'Invocation record 2: Weights and features must have the same length.' | diff -u - "$qa/err"

    work_batch() {
        cat work_budget.insi
        printf '%s\n' '%%' 'burn(256)' 'burn(256)' 'burn(256)' \
            'burn(256)' 'burn(256)' 'burn(256)' "burn($1)"
    }
    work_batch 94 | "$qa/seed" > "$qa/out" 2> "$qa/err"
    printf '%s\n' 32640 32640 32640 32640 32640 32640 4371 | diff -u - "$qa/out"
    test ! -s "$qa/err"
    if work_batch 95 | "$qa/seed" > "$qa/out" 2> "$qa/err"; then
        exit 1
    else
        test "$?" -eq 2
    fi
    test ! -s "$qa/out"
    printf '%s\n' 'Invocation record 7: Execution exceeds 8192 work units.' | diff -u - "$qa/err"

    { cat checks.insi; printf '%s\n' '%%' 'increment(0)' 'read_lane([-4096,4096],1)'; } |
        "$qa/seed" > "$qa/out" 2> "$qa/err"
    printf '%s\n' 1 4096 | diff -u - "$qa/out"
    test ! -s "$qa/err"
    expect_line identifiers.insi 'identifier_end("sum_2+=7",0)' '5'
    expect_line identifiers.insi 'identifier_end("9abc!",1)' '4'
    expect_line identifiers.insi 'identifier_end(hex"5f414200FF",0)' '3'
    expect_line identifiers.insi 'byte_count("")' '0'
    expect_line byte_checks.insi 'byte_at(hex"00FF",1)' '255'
    expect_line byte_checks.insi 'first_sum([-2],"A")' '63'
    expect_rejection identifiers.insi 'identifier_end("9abc!",0)' 'Expected an ASCII identifier start.'
    expect_rejection byte_checks.insi 'byte_at(hex"FF",1)' 'Array index is out of range.'
    expect_rejection identifiers.insi 'byte_count(hex"0")' 'Expected printable ASCII in quotes or pairs of hexadecimal byte digits.'

    if { cat identifiers.insi
         printf '%s\n' '%%' 'identifier_end("sum_2+=7",0)' 'byte_count(hex"4x")'
       } | "$qa/seed" > "$qa/out" 2> "$qa/err"; then
        exit 1
    else
        test "$?" -eq 2
    fi
    test ! -s "$qa/out"
    printf '%s\n' 'Invocation record 2: Expected printable ASCII in quotes or pairs of hexadecimal byte digits.' | diff -u - "$qa/err"
    expect_line text_checks.insi 'heading(0)' 'InsiLang ready'
    expect_line text_checks.insi 'blank(0)' ''
    expect_line text_checks.insi 'note(1)' 'ready'
    expect_rejection text_checks.insi 'note(0)' 'Value must be positive.'

    { cat classify.insi
      printf '%s\n' '%%' 'classify_text([1,8,-12],[18,3,0])' 'classify_text([1,8,-12],[-4,4,1])' 'weighted_total([1,8,-12],[6,4,1])'
    } | "$qa/seed" > "$qa/out" 2> "$qa/err"
    printf '%s\n' 'prioritize' 'standard queue' 26 | diff -u - "$qa/out"
    test ! -s "$qa/err"
    if { cat classify.insi
         printf '%s\n' '%%' 'classify_text([1,8,-12],[18,3,0])' 'weighted_total([1,8,-12],[6,4,1])' 'classify_text([1],[2,3])'
       } | "$qa/seed" > "$qa/out" 2> "$qa/err"; then
        exit 1
    else
        test "$?" -eq 2
    fi
    test ! -s "$qa/out"
    printf '%s\n' 'Invocation record 3: Weights and features must have the same length.' | diff -u - "$qa/err"
    if { printf '%s\n' 'fn message(x) -> text'
         printf '    "%97s"\n' ''
         printf '%s\n' '%%' 'message(0)'
       } | "$qa/seed" > "$qa/out" 2> "$qa/err"; then
        exit 1
    else
        test "$?" -eq 2
    fi
    test ! -s "$qa/out"
    printf '%s\n' 'Source line 2: A text result needs at most 96 printable ASCII bytes.' | diff -u - "$qa/err"
    if { printf '%s\n' 'fn message(x) -> text' '    "hello"' 'fn formula(x)' \
             '    message(x) + 1' '%%' 'formula(0)'
       } | "$qa/seed" > "$qa/out" 2> "$qa/err"; then
        exit 1
    else
        test "$?" -eq 2
    fi
    test ! -s "$qa/out"
    printf '%s\n' 'Source line 4: A text function cannot be called in an expression.' | diff -u - "$qa/err"
    expect_line division_checks.insi 'quotient(7,3)' '2'
    expect_line division_checks.insi 'quotient(-7,3)' '-2'
    expect_line division_checks.insi 'quotient(-7,-3)' '2'
    expect_line division_checks.insi 'quotient(-9223372036854775808,1)' '-9223372036854775808'
    expect_line division_checks.insi 'operator_order(18,3)' '13'
    expect_rejection division_checks.insi 'quotient(1,0)' 'Division by zero.'
    expect_rejection division_checks.insi 'quotient(-9223372036854775808,-1)' 'Integer outside signed 64-bit range.'
    expect_line fixed_point.insi 'score_hundredths([125,-50],[160,30])' '185'
    expect_line fixed_point.insi 'score_hundredths([125,-50],[30,160])' '-42'
    expect_line fixed_point.insi 'classify_hundredths([100],[99])' 'below threshold'
    expect_line fixed_point.insi 'classify_hundredths([100],[100])' 'at or above threshold'
    if { cat division_checks.insi
         printf '%s\n' '%%' 'quotient(12,3)' 'quotient(2,0)'
       } | "$qa/seed" > "$qa/out" 2> "$qa/err"; then
        exit 1
    else
        test "$?" -eq 2
    fi
    test ! -s "$qa/out"
    printf '%s\n' 'Invocation record 2: Division by zero.' | diff -u - "$qa/err"
    expect_line dense_row.insi 'input_columns([160,30])' '2'
    expect_line dense_row.insi 'matrix_rows([125,-50,-100,75],[160,30])' '2'
    expect_line dense_row.insi 'dense_row_hundredths([125,-50,-100,75],[160,30],0)' '185'
    expect_line dense_row.insi 'dense_row_hundredths([125,-50,-100,75],[160,30],1)' '-137'
    expect_line dense_row.insi 'dense_row_hundredths([125,-50,-100,75],[30,160],0)' '-42'
    expect_line dense_row.insi 'dense_row_hundredths([125,-50,-100,75],[30,160],1)' '90'
    expect_rejection dense_row.insi 'dense_row_hundredths([125,-50,-100],[160,30],0)' 'Flattened weight count must be a multiple of the feature count.'
    expect_rejection dense_row.insi 'dense_row_hundredths([125,-50,-100,75],[160,30],-1)' 'Row is outside the matrix.'
    expect_rejection dense_row.insi 'dense_row_hundredths([125,-50,-100,75],[160,30],2)' 'Row is outside the matrix.'
    expect_rejection dense_row.insi 'dense_row_hundredths([125,-50,-100,75],[160,30])' 'Invalid source or invocation syntax.'
    if { printf '%s\n' 'fn scalar(a,b,c: [byte])' '    c' '%%' 'scalar(1,2,3)'; } |
        "$qa/seed" > "$qa/out" 2> "$qa/err"; then
        exit 1
    else
        test "$?" -eq 2
    fi
    test ! -s "$qa/out"
    printf '%s\n' 'Source line 1: Invalid source or invocation syntax.' | diff -u - "$qa/err"
    if { cat dense_row.insi
         printf '%s\n' '%%' 'dense_row_hundredths([125,-50,-100,75],[160,30],0)' 'dense_row_hundredths([125,-50,-100,75],[160,30],2)'
       } | "$qa/seed" > "$qa/out" 2> "$qa/err"; then
        exit 1
    else
        test "$?" -eq 2
    fi
    test ! -s "$qa/out"
    printf '%s\n' 'Invocation record 2: Row is outside the matrix.' | diff -u - "$qa/err"
    expect_line adjusted_score.insi 'adjusted_score([125,-50],[160,30],20)' '205'
    expect_line adjusted_score.insi 'adjusted_score([125,-50],[30,160],20)' '-22'
    expect_line adjusted_score.insi 'adjusted_score([125,-50],[160,30],-85)' '100'
    expect_line adjusted_score.insi 'adjusted_label([125,-50],[160,30],-85)' 'at or above threshold'
    expect_line adjusted_score.insi 'adjusted_label([125,-50],[160,30],-86)' 'below threshold'
    expect_rejection adjusted_score.insi 'adjusted_score([125,-50],[160,30],9223372036854775807)' 'Integer outside signed 64-bit range.'
    expect_rejection adjusted_score.insi 'adjusted_score([1],[1,2],20)' 'Weights and features must have the same length.'

    reject_inline() {
        diagnostic=$1
        shift
        if printf '%s\n' "$@" | "$qa/seed" > "$qa/out" 2> "$qa/err"; then
            return 1
        else
            test "$?" -eq 2
        fi
        test ! -s "$qa/out"
        printf '%s\n' "$diagnostic" | diff -u - "$qa/err"
    }
    reject_inline 'Source line 3: Duplicate name in its scope.' \
        'fn f(x)' '    let a = x' '    let a = x + 1' '    a' '%%' 'f(1)'
    reject_inline 'Source line 2: Unknown name or forward function call.' \
        'fn f(x)' '    let a = b' '    let b = x' '    b' '%%' 'f(1)'
    reject_inline 'Source line 3: Unknown name or forward function call.' \
        'fn f(x)' '    let a = x' '    let b = b + a' '    b' '%%' 'f(1)'
    reject_inline 'Source line 5: At most three immutable bindings are allowed per function.' \
        'fn f(x)' '    let a = x' '    let b = a' '    let c = b' '    let d = c' '    d' '%%' 'f(1)'
    if { cat adjusted_score.insi
         printf '%s\n' '%%' 'adjusted_score([125,-50],[160,30],20)' 'adjusted_label([125,-50],[160,30],-85)' \
             'adjusted_score([125,-50],[160,30],9223372036854775807)'
       } | "$qa/seed" > "$qa/out" 2> "$qa/err"; then
        exit 1
    else
        test "$?" -eq 2
    fi
    test ! -s "$qa/out"
    printf '%s\n' 'Invocation record 3: Integer outside signed 64-bit range.' | diff -u - "$qa/err"
    reject_frame() {
        diagnostic=$1
        fixture=$2
        shift 2
        if { cat "$fixture"; printf '%s\n' '%%' "$@"; } |
            "$qa/seed" > "$qa/out" 2> "$qa/err"; then
            return 1
        else
            test "$?" -eq 2
        fi
        test ! -s "$qa/out"
        printf '%s\n' "$diagnostic" | diff -u - "$qa/err"
    }
    reject_frame 'Source line 3: Unknown name or forward function call.' \
        diagnostic_typo.insi 'count(4)'
    if printf '\r\n%s\r\n' 'fn count(item)' '    let doubled = item + item' \
           '    doble + 1' '%%' 'count(4)' | "$qa/seed" > "$qa/out" 2> "$qa/err"; then
        exit 1
    else
        test "$?" -eq 2
    fi
    test ! -s "$qa/out"
    printf '%s\n' 'Source line 6: Unknown name or forward function call.' | diff -u - "$qa/err"
    reject_frame 'Invocation record 3: Unknown name or forward function call.' \
        division_checks.insi 'quotient(8,2)' '' 'quotient(3,1)' 'private_demo_marker(3)'
    reject_frame 'Invocation record 2: Weights and features must have the same length.' \
        classify.insi 'classify_text([1,8,-12],[18,3,0])' '' ' ' 'classify_text([1],[2,3])'
    if { cat division_checks.insi
         printf '%s\n' '%%'
         n=1
         while [ "$n" -lt 12 ]; do printf '%s\n' 'quotient(2,1)'; n=$((n+1)); done
         printf '%s\n' 'quotient(3,0)'
       } | "$qa/seed" > "$qa/out" 2> "$qa/err"; then
        exit 1
    else
        test "$?" -eq 2
    fi
    test ! -s "$qa/out"
    printf '%s\n' 'Invocation record 12: Division by zero.' | diff -u - "$qa/err"
    if printf '%s\n' 'fn id(x)' '    x' | "$qa/seed" > "$qa/out" 2> "$qa/err"; then
        exit 1
    else
        test "$?" -eq 2
    fi
    test ! -s "$qa/out"
    printf '%s\n' 'Source line 3: Invalid source or invocation syntax.' | diff -u - "$qa/err"
    if printf '%4097s' '' | "$qa/seed" > "$qa/out" 2> "$qa/err"; then
        exit 1
    else
        test "$?" -eq 2
    fi
    test ! -s "$qa/out"
    printf '%s\n' 'Source and invocation exceed 4096 bytes.' | diff -u - "$qa/err"
    { cat division_checks.insi; printf '%s\n' '%%' 'quotient(8,2)' 'quotient(-9,2)'; } |
        "$qa/seed" > "$qa/out" 2> "$qa/err"
    printf '%s\n' 4 -4 | diff -u - "$qa/out"
    test ! -s "$qa/err"
    printf '%s\n' '89 evaluator checks passed'
)
```

This reproduces 89 deterministic checks, not the larger randomized
development run. The [main evaluator guide](README.md) lists the hard caps
and distinguishes the hexadecimal seed from a self-hosted compiler.
