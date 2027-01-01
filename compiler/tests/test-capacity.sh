#!/usr/bin/env bash
# Exercise the complete bounded symbol table, including a single hash bucket.
set -euo pipefail
export LC_ALL=C
umask 077
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
case $# in
    1) compile=("$1"); runner='';;
    2) compile=("$1" "$2"); runner=$1;;
    *) printf '%s\n' 'usage: test-capacity.sh COMPILER | test-capacity.sh WASI_RUNNER COMPILER' >&2; exit 2;;
esac
run() {
    chmod 700 "$1"
    if [[ -z $runner ]]; then "$1"; else "$runner" "$1"; fi
}
name_for() {
    local i=$1 b
    printf f
    # az and bY contribute the same value to the compiler's 33x hash.
    for ((b=0;b<9;b++)); do
        if (( (i >> b) & 1 )); then printf az; else printf bY; fi
    done
}
for ((i=0;i<511;i++)); do names[i]=$(name_for "$i"); done
{
    printf 'fn main(n)\n    if %s(0) == 511\n        let a = send(0,65)\n        1\n    else\n        fail "collision chain"\n' "${names[510]}"
    printf 'fn %s(n)\n    n + 1\n' "${names[0]}"
    for ((i=1;i<511;i++)); do
        printf 'fn %s(n)\n    %s(n) + 1\n' "${names[i]}" "${names[i-1]}"
    done
} > "$work/source.insi"
"${compile[@]}" < "$work/source.insi" > "$work/collision"
run "$work/collision" < /dev/null | cmp - <(printf A)
reject() {
    local code=$1 source=$2 rc=0
    "${compile[@]}" < "$source" > "$work/rejected" 2> "$work/error" || rc=$?
    test "$rc" -eq 2
    test ! -s "$work/rejected"
    grep -Eq "^Insi E$code at byte [0-9]+:" "$work/error"
}
cp "$work/source.insi" "$work/over.insi"
printf 'fn extra(n)\n    n\n' >> "$work/over.insi"
reject 7 "$work/over.insi"
# Exercise the final symbol records with distinct nominal type metadata.
{
    for ((i=0;i<32;i++)); do printf 'enum E%d\n    x\n    y\n' "$i"; done
    for ((i=0;i<28;i++)); do printf 'struct S%d\n    value: E31\n' "$i"; done
    for ((i=0;i<450;i++)); do printf 'fn g%d(n)\n    n\n' "$i"; done
    printf 'fn typed(v: S27) -> S27\n    v\n'
    printf 'fn main(n)\n    if typed(S27(E31.y)).value == E31.y\n        let a = send(0,65)\n        1\n    else\n        fail "enum metadata"\n'
} > "$work/typed.insi"
"${compile[@]}" < "$work/typed.insi" > "$work/typed"
run "$work/typed" < /dev/null | cmp - <(printf A)
sed 's/typed(S27(E31.y))/typed(S26(E31.y))/' "$work/typed.insi" > "$work/mixed.insi"
reject 8 "$work/mixed.insi"
printf '%s\n' 'PASS: 512 declarations, colliding forward and backward calls, typed final slots, overflow and mismatch rejection.'


# Inline or runtime-helper reads share the same exact bounds, side effects,
# arity/type checking, output withholding and retained 64 KiB input cap.
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
"${compile[@]}" < "$here/read-inline.insi" > "$work/read"
printf '\000\021\042\063' | run "$work/read" | cmp - <(printf 'A\021\042\063\001')
for mode in 1 2 3 5; do
    rc=0
    printf "\\$(printf '%03o' "$mode")" | run "$work/read" > "$work/read-rejected" 2> "$work/read-error" || rc=$?
    test "$rc" -eq 2 && test ! -s "$work/read-rejected"
done
rc=0
run "$work/read" </dev/null > "$work/read-rejected" 2> "$work/read-error" || rc=$?
test "$rc" -eq 2 && test ! -s "$work/read-rejected"
{ printf '\004'; head -c 65534 /dev/zero; printf Z; } | run "$work/read" | cmp - <(printf AZ)
rc=0
{ printf '\004'; head -c 65535 /dev/zero; printf Z; } | run "$work/read" > "$work/read-rejected" 2> "$work/read-error" || rc=$?
test "$rc" -eq 2 && test ! -s "$work/read-rejected"
for expr in 'read(true)' 'read(0,1)'; do
    printf 'fn main(n)\n    %s\n' "$expr" > "$work/read-invalid.insi"
    reject 8 "$work/read-invalid.insi"
done
printf '%s\n' 'PASS: checked read arguments, single evaluation, invalid bounds/type/arity, withheld output and full input capacity.'

# Adjacent immutable arithmetic must be identical to the generic stack
# form, including both operand orders and checked overflow withholding.
root=$(cd -- "$here/../.." && pwd -P)
cat "$root/stdlib/native/"{io,binary}.insi "$here/x64-adjacent-arithmetic.insi" | "${compile[@]}" > "$work/arithmetic"
arithmetic_input() {
    printf "\\$(printf '%03o' "$1")"
    printf '%b' "$2"
    printf '%b' "$3"
}
expected=(8 -2 15 10 10 -4 4 21 21 56 3 35)
for mode in "${!expected[@]}"; do
    arithmetic_input "$mode" '\000\000\000\000\000\000\000\003' '\000\000\000\000\000\000\000\005' |
        run "$work/arithmetic" | cmp - <(printf 'A%s' "${expected[$mode]}")
done
# Signed maximum+one, signed minimum-one, and maximum*two must withhold A.
for mode in 0 1 2; do
    rc=0
    if [[ $mode == 1 ]]; then
        arithmetic_input "$mode" '\200\000\000\000\000\000\000\000' '\000\000\000\000\000\000\000\001'
    else
        arithmetic_input "$mode" '\177\377\377\377\377\377\377\377' '\000\000\000\000\000\000\000\002'
    fi | run "$work/arithmetic" > "$work/arithmetic-rejected" 2> "$work/arithmetic-error" || rc=$?
    test "$rc" -eq 2 && test ! -s "$work/arithmetic-rejected"
done
printf '%s\n' 'PASS: direct immutable operand arithmetic, exact signed values and overflow withholding.'

# Selected-only scalar arithmetic, including nonselected overflow and
# original evaluation order; these fixtures also run on ordinary WASI.
cat "$root/stdlib/native/"{io,binary}.insi "$here/x64-scalar-select.insi" | "${compile[@]}" > "$work/select"
select_input() {
    printf "\\$(printf '%03o' "$1")"
    printf '%b' "$2" "$3" "$4"
}
three='\000\000\000\000\000\000\000\003'
five='\000\000\000\000\000\000\000\005'
seven='\000\000\000\000\000\000\000\007'
zero='\000\000\000\000\000\000\000\000'
one='\000\000\000\000\000\000\000\001'
huge='\033\301\155\147\116\310\000\000'
select_expected=(24 -1 9 3 16 8 '10,3' 56 15)
for mode in "${!select_expected[@]}"; do
    select_input "$mode" "$three" "$five" "$seven" |
        run "$work/select" | cmp - <(printf 'A%s' "${select_expected[$mode]}")
done
select_input 0 "$zero" "$one" "$huge" | run "$work/select" | cmp - <(printf A6000000000000000000)
rc=0
select_input 0 "$one" "$zero" "$huge" | run "$work/select" > "$work/select-rejected" 2> "$work/select-error" || rc=$?
test "$rc" -eq 2 && test ! -s "$work/select-rejected"
for fixture in args nested refuse; do
    cat "$root/stdlib/native/io.insi" "$here/x64-scalar-inline-$fixture.insi" | "${compile[@]}" > "$work/inline-$fixture"
done
run "$work/inline-args" </dev/null | cmp - <(printf '20,12345678')
run "$work/inline-nested" </dev/null | cmp - <(printf '3,1234')
rc=0
run "$work/inline-refuse" </dev/null > "$work/inline-rejected" 2> "$work/inline-error" || rc=$?
test "$rc" -eq 2 && test ! -s "$work/inline-rejected"
grep -Fq 'Argument failed.' "$work/inline-error"
printf '%s\n' 'PASS: selected-only checked scalar arithmetic, ordered arguments, nested calls and refusal.'

# The portable Linux x64 ABI has exact physical stack and logical call
# limits. The candidate must admit the final legal call and refuse the next.
if [[ -z $runner && $(uname -s) == Linux && $(uname -m) == x86_64 ]]; then
    for fixture in fuel stack; do
        "${compile[@]}" < "$here/x64-scalar-inline-$fixture.insi" > "$work/inline-$fixture"
    done
    printf '\003\377\373\376' | run "$work/inline-fuel" | cmp - <(printf AB)
    rc=0
    printf '\003\377\373\377' | run "$work/inline-fuel" > "$work/fuel-rejected" 2> "$work/fuel-error" || rc=$?
    test "$rc" -eq 2 && test ! -s "$work/fuel-rejected"
    printf '\252\247' | run "$work/inline-stack" | cmp - <(printf AB)
    rc=0
    printf '\252\250' | run "$work/inline-stack" > "$work/stack-rejected" 2> "$work/stack-error" || rc=$?
    test "$rc" -eq 2 && test ! -s "$work/stack-rejected"
    printf '%s\n' 'PASS: exact Linux x64 logical call and stack floor boundaries.'
    # Generic checked byte fold, bounded cold ledger, actual argv entry and
    # exact logical-call / stack-floor boundaries through the optimized path.
    for suffix in '' -fuel -stack -argv -ledger; do
        "${compile[@]}" < "$here/x64-fold-cold${suffix}.insi" > "$work/fold${suffix}"
        chmod 700 "$work/fold${suffix}"
    done
    printf '\001\002\003' | run "$work/fold" | cmp - <(printf A)
    printf '\001\002\003' | run "$work/fold-ledger" | cmp - <(printf A)
    printf '\001' | "$work/fold-argv" Z | cmp - <(printf A)
    for payload in '' '\001\002'; do
        rc=0; printf '%b' "$payload" | run "$work/fold" > "$work/fold-rejected" 2> "$work/fold-error" || rc=$?
        test "$rc" -eq 2 && test ! -s "$work/fold-rejected"
    done
    { printf '\003\377\373\376'; head -c 65532 /dev/zero; } | run "$work/fold-fuel" | cmp - <(printf AB)
    rc=0
    { printf '\003\377\373\377'; head -c 65532 /dev/zero; } | run "$work/fold-fuel" > "$work/fold-rejected" 2> "$work/fold-error" || rc=$?
    test "$rc" -eq 2 && test ! -s "$work/fold-rejected"
    printf '\000\252\246' | run "$work/fold-stack" | cmp - <(printf AB)
    rc=0
    printf '\000\252\247' | run "$work/fold-stack" > "$work/fold-rejected" 2> "$work/fold-error" || rc=$?
    test "$rc" -eq 2 && test ! -s "$work/fold-rejected"
    printf '%s\n' 'PASS: checked byte folds, cold ledger, argv and exact fold call/stack boundaries.'
fi

# Adjacent computed/immutable pairs and ordinary fallbacks use identical
# scalar arguments and side-effect ordering.
cat "$root/stdlib/native/io.insi" "$here/x64-scalar-inline-pair.insi" | "${compile[@]}" > "$work/inline-pair"
pair_expected=('4,0' '4,3' '4,35' '4,0' '5,0' '4,0')
for mode in "${!pair_expected[@]}"; do
    printf "\\$(printf '%03o' "$mode")\003\005" |
        run "$work/inline-pair" | cmp - <(printf '%s' "${pair_expected[$mode]}")
done
printf '%s\n' 'PASS: adjacent computed and immutable scalar arguments, nested and effectful fallback.'

# Signed division/remainder with literal divisors 3..127. Expected bytes
# are independent signed-integer results, not the output of either compiler.
cat "$root/stdlib/native/"{io,binary}.insi "$here/x64-positive-literal-division.insi" | "${compile[@]}" > "$work/literal-division"
gzip -dc "$here/x64-positive-literal-division-input.bin.gz" > "$work/literal-input"
gzip -dc "$here/x64-positive-literal-division-output.bin.gz" > "$work/literal-expected"
test "$(wc -c < "$work/literal-input")" -eq 256
test "$(wc -c < "$work/literal-expected")" -eq 64000
run "$work/literal-division" < "$work/literal-input" | cmp - "$work/literal-expected"
cat "$root/stdlib/native/"{io,binary}.insi "$here/x64-positive-literal-division-guards.insi" | "${compile[@]}" > "$work/literal-guards"
literal_bytes() {
    local hex=$1 escaped
    escaped=$(printf '%s' "$hex" | sed 's/../\\x&/g')
    printf '%b' "$escaped"
}
literal_cases=0; literal_refused=0
while IFS=$'\t' read -r input expected_status expected_output; do
    test "${#input}" -eq 34
    literal_cases=$((literal_cases+1))
    rc=0
    literal_bytes "$input" | run "$work/literal-guards" > "$work/literal-actual" 2> "$work/literal-error" || rc=$?
    test "$rc" -eq "$expected_status"
    if [[ $expected_status == 0 ]]; then
        literal_bytes "$expected_output" | cmp - "$work/literal-actual"
    else
        test ! -s "$work/literal-actual"
        literal_refused=$((literal_refused+1))
    fi
done < "$here/x64-positive-literal-division-guards.cases"
test "$literal_cases" -eq 30; test "$literal_refused" -eq 9
printf '%s\n' 'PASS: 8000 independent signed literal quotient/remainder results; 30 checked evaluation cases (9 refusals).'

# Pair-register leaf selection is tested against independent exact signed
# results, including all predicates, selected-only overflow, and fallbacks.
cat "$root/stdlib/native/"{io,binary}.insi "$here/x64-pair-direct.insi" | "${compile[@]}" > "$work/pair-direct"
pair_cases=0; pair_refused=0
while IFS=$'\t' read -r input expected_status expected_output; do
    test "${#input}" -eq 34
    pair_cases=$((pair_cases+1))
    rc=0
    literal_bytes "$input" | run "$work/pair-direct" > "$work/pair-actual" 2> "$work/pair-error" || rc=$?
    test "$rc" -eq "$expected_status"
    if [[ $expected_status == 0 ]]; then
        test "${#expected_output}" -eq 18
        literal_bytes "$expected_output" | cmp - "$work/pair-actual"
    else
        test "$expected_output" = '-'
        test ! -s "$work/pair-actual"
        pair_refused=$((pair_refused+1))
    fi
done < "$here/x64-pair-direct.cases"
test "$pair_cases" -eq 306; test "$pair_refused" -eq 125
printf '%s\n' 'PASS: 306 direct pair signed arithmetic cases (125 refusals), including unsupported paths.'
