#!/usr/bin/env bash
# Independent pure ordered set conformance for native and explicit WASI host.
set -euo pipefail
export LC_ALL=C
umask 077
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
case $# in
    1) compiler=("$1"); runner=;;
    2) compiler=("$1" "$2"); runner=$1;;
    *) printf '%s\n' 'usage: test-ordered-set.sh VERIFIED_NATIVE_COMPILER' '       test-ordered-set.sh WASI_RUNNER VERIFIED_WASI_COMPILER' >&2; exit 2;;
esac
run() {
    if [[ -n $runner ]]; then "$runner" "$1"; else "$1"; fi
}
cat "$root/stdlib/native/io.insi" "$root/stdlib/collections/ordered_set.insi" "$root/compiler/tests/ordered-set-suite.insi" | "${compiler[@]}" > "$work/suite"
cat "$root/stdlib/collections/ordered_set.insi" "$root/compiler/tests/ordered-set-errors.insi" | "${compiler[@]}" > "$work/errors"
chmod 700 "$work/suite" "$work/errors"
run "$work/suite" < /dev/null | cmp - <(printf 'Ordered set checks passed\n')
for case in A B C D E F G H I; do
    rc=0; printf '%s' "$case" | run "$work/errors" > "$work/out" 2> "$work/err" || rc=$?
    [[ $rc == 2 && ! -s $work/out && -s $work/err ]]
done
printf '%s\n' 'PASS: ordered integer set signed extrema, 4096 mixed reference updates, full 65534-key capacity, maximal shifts, adjacent storage, rank/index ordering and nine invalid contract refusals.'


# Optional independent dense bitset, compiled separately from ordered set.
cat "$root/stdlib/native/io.insi" "$root/stdlib/collections/bitset.insi" "$root/compiler/tests/bitset-suite.insi" | "${compiler[@]}" > "$work/bitset-suite"
cat "$root/stdlib/collections/bitset.insi" "$root/compiler/tests/bitset-errors.insi" | "${compiler[@]}" > "$work/bitset-errors"
cat "$root/stdlib/native/io.insi" "$root/stdlib/native/binary.insi" "$root/stdlib/collections/bitset.insi" "$root/compiler/tests/bitset-fixture.insi" | "${compiler[@]}" > "$work/bitset-fixture"
chmod 700 "$work/bitset-suite" "$work/bitset-errors" "$work/bitset-fixture"
run "$work/bitset-suite" </dev/null | cmp - <(printf 'Bitset checks passed\n')
for case in {A..W}; do
    case $case in
        A|B|C|D) expected='Invalid bitset domain.';;
        E|F|G|H|I|J) expected='Invalid bitset region.';;
        K|L|O|P) expected='Invalid bitset size.';;
        M|N) expected='Invalid bitset word.';;
        Q|R|S|T) expected='Bitset key outside domain.';;
        U) expected='Invalid bitset mutation.';;
        V|W) expected='Invalid bitset bit.';;
    esac
    rc=0
    printf '%s' "$case" | run "$work/bitset-errors" > "$work/out" 2> "$work/err" || rc=$?
    [[ $rc == 2 && ! -s $work/out ]]
    printf '%s\n' "$expected" | cmp - "$work/err"
done
if base64 -d </dev/null >/dev/null 2>&1; then decoder=(base64 -d); else decoder=(base64 -D); fi
streams=0
operations=0
while IFS='|' read -r count input expected extra; do
    [[ -z $extra && $count =~ ^(0|[1-9][0-9]{0,3})$ && $count -le 4096 ]]
    printf '%s' "$input" | "${decoder[@]}" > "$work/bitset-input"
    printf '%s' "$expected" | "${decoder[@]}" > "$work/bitset-expected"
    [[ $(wc -c < "$work/bitset-input") -eq $((4+5*count)) && $(wc -c < "$work/bitset-expected") -eq $((4+count)) ]]
    run "$work/bitset-fixture" < "$work/bitset-input" > "$work/bitset-actual" 2> "$work/err"
    [[ ! -s $work/err ]]
    cmp "$work/bitset-expected" "$work/bitset-actual"
    streams=$((streams+1)); operations=$((operations+count))
done < "$root/compiler/tests/fixtures/bitset.cases"
[[ $streams == 7 && $operations == 9509 ]]
printf '%s\n' 'PASS: dense bitset 4096 direct-reference updates, exact 65536-slot capacity, signed boundaries/canaries, 7 independent streams with 9509 operations and 23 exact refusals.'

# Independent disjoint-set conformance, compiled separately.
cat "$root/stdlib/native/io.insi" "$root/stdlib/collections/disjoint_set.insi" "$root/compiler/tests/disjoint-set-suite.insi" | "${compiler[@]}" > "$work/dset-suite"
cat "$root/stdlib/collections/disjoint_set.insi" "$root/compiler/tests/disjoint-set-errors.insi" | "${compiler[@]}" > "$work/dset-errors"
cat "$root/stdlib/native/binary.insi" "$root/stdlib/collections/disjoint_set.insi" "$root/compiler/tests/disjoint-set-fixture.insi" | "${compiler[@]}" > "$work/dset-fixture"
chmod 700 "$work/dset-suite" "$work/dset-errors" "$work/dset-fixture"
run "$work/dset-suite" < /dev/null | cmp - <(printf 'Disjoint set checks passed\n')
for case in {A..Z} a; do
    case $case in
        A|B|C|D) expected='Invalid disjoint set domain.';;
        E|F|G|H|I|J|K) expected='Invalid disjoint set region.';;
        L|M|N|T) expected='Invalid disjoint set count.';;
        O|P|Q|R|S|U|Z|a) expected='Invalid disjoint set link.';;
        V|W|X|Y) expected='Disjoint set key outside domain.';;
    esac
    rc=0
    printf '%s' "$case" | run "$work/dset-errors" > "$work/out" 2> "$work/err" || rc=$?
    [[ $rc == 2 && ! -s $work/out ]]
    printf '%s\n' "$expected" | cmp - "$work/err"
done
streams=0
operations=0
while IFS='|' read -r count input expected extra; do
    [[ -z $extra && $count =~ ^(0|[1-9][0-9]{0,3})$ && $count -le 4096 ]]
    printf '%s' "$input" | "${decoder[@]}" > "$work/dset-input"
    printf '%s' "$expected" | "${decoder[@]}" > "$work/dset-expected"
    [[ $(wc -c < "$work/dset-input") -eq $((4+9*count)) && $(wc -c < "$work/dset-expected") -eq $((4+4*count)) ]]
    run "$work/dset-fixture" < "$work/dset-input" > "$work/dset-actual" 2> "$work/err"
    [[ ! -s $work/err ]]
    cmp "$work/dset-expected" "$work/dset-actual"
    streams=$((streams+1)); operations=$((operations+count))
done < "$root/compiler/tests/fixtures/disjoint-set.cases"
[[ $streams == 7 && $operations == 7498 ]]
printf '%s\n' 'PASS: bounded disjoint set connectivity, deterministic roots, full 65536-slot capacity, adjacent guards, seven independent streams with 7498 operations and 27 exact refusals.'

# Independent incrementally weighted prefix tree, compiled separately.
cat "$root/stdlib/native/io.insi" "$root/stdlib/collections/weight_tree.insi" "$root/compiler/tests/weight-tree-suite.insi" | "${compiler[@]}" > "$work/wtree-suite"
cat "$root/stdlib/collections/weight_tree.insi" "$root/compiler/tests/weight-tree-errors.insi" | "${compiler[@]}" > "$work/wtree-errors"
cat "$root/stdlib/native/binary.insi" "$root/stdlib/collections/weight_tree.insi" "$root/compiler/tests/weight-tree-fixture.insi" | "${compiler[@]}" > "$work/wtree-fixture"
chmod 700 "$work/wtree-suite" "$work/wtree-errors" "$work/wtree-fixture"
run "$work/wtree-suite" < /dev/null | cmp - <(printf 'Weight tree checks passed\n')
for case in {A..Z} {a..i}; do
    case $case in
        A|B|C|D) expected='Invalid weight tree domain.';;
        E|F|G|H|I|J|K) expected='Invalid weight tree region.';;
        L|M) expected='Invalid weight tree total.';;
        N|O|P|Q) expected='Weight tree key outside domain.';;
        R|S) expected='Invalid weight tree amount.';;
        T) expected='Weight tree total overflow.';;
        U) expected='Weight tree subtraction exceeds point.';;
        V|W|X|Y|Z) expected='Weight tree range outside domain.';;
        a|b|c) expected='Weight tree rank outside total.';;
        d|e|f|g|h|i) expected='Invalid weight tree node.';;
    esac
    rc=0
    printf '%s' "$case" | run "$work/wtree-errors" > "$work/out" 2> "$work/err" || rc=$?
    [[ $rc == 2 && ! -s $work/out ]]
    printf '%s\n' "$expected" | cmp - "$work/err"
done
streams=0
operations=0
while IFS='|' read -r count input expected extra; do
    [[ -z $extra && $count =~ ^(0|[1-9][0-9]{0,3})$ && $count -le 2048 ]]
    printf '%s' "$input" | "${decoder[@]}" > "$work/wtree-input"
    printf '%s' "$expected" | "${decoder[@]}" > "$work/wtree-expected"
    [[ $(wc -c < "$work/wtree-input") -eq $((4+17*count)) && $(wc -c < "$work/wtree-expected") -eq $((8+8*count)) ]]
    run "$work/wtree-fixture" < "$work/wtree-input" > "$work/wtree-actual" 2> "$work/err"
    [[ ! -s $work/err ]]
    cmp "$work/wtree-expected" "$work/wtree-actual"
    streams=$((streams+1)); operations=$((operations+count))
done < "$root/compiler/tests/fixtures/weight-tree.cases"
[[ $streams == 7 && $operations == 3913 ]]
printf '%s\n' 'PASS: bounded weight tree, all 65534 lowbit values, signed total extrema and rank boundaries, full scratch and adjacent guards, 3913 independent operations and 35 exact refusals.'

# Independent canonical interval collection, compiled separately.
cat "$root/stdlib/native/io.insi" "$root/stdlib/collections/interval_set.insi" "$root/compiler/tests/interval-set-suite.insi" | "${compiler[@]}" > "$work/iset-suite"
cat "$root/stdlib/collections/interval_set.insi" "$root/compiler/tests/interval-set-errors.insi" | "${compiler[@]}" > "$work/iset-errors"
cat "$root/stdlib/native/binary.insi" "$root/stdlib/collections/interval_set.insi" "$root/compiler/tests/interval-set-fixture.insi" | "${compiler[@]}" > "$work/iset-fixture"
chmod 700 "$work/iset-suite" "$work/iset-errors" "$work/iset-fixture"
run "$work/iset-suite" < /dev/null | cmp - <(printf 'Interval set checks passed\n')
for case in {A..Z}; do
    case $case in
        A|B|C|D) expected='Invalid interval set capacity.';;
        E|F|G|H|I|J|Y) expected='Invalid interval set region.';;
        K|L|X) expected='Invalid interval set size.';;
        M|N|O|P|Q|R) expected='Invalid interval set range.';;
        S|T|Z) expected='Interval set index outside size.';;
        U|V|W) expected='Invalid interval set order.';;
    esac
    rc=0
    printf '%s' "$case" | run "$work/iset-errors" > "$work/out" 2> "$work/err" || rc=$?
    [[ $rc == 2 && ! -s $work/out ]]
    printf '%s\n' "$expected" | cmp - "$work/err"
done
streams=0
operations=0
while IFS='|' read -r count input expected extra; do
    [[ -z $extra && $count =~ ^(0|[1-9][0-9]{0,3})$ && $count -le 2048 ]]
    printf '%s' "$input" | "${decoder[@]}" > "$work/iset-input"
    printf '%s' "$expected" | "${decoder[@]}" > "$work/iset-expected"
    [[ $(wc -c < "$work/iset-input") -eq $((4+17*count)) && $(wc -c < "$work/iset-expected") -eq $((8+8*count)) ]]
    run "$work/iset-fixture" < "$work/iset-input" > "$work/iset-actual" 2> "$work/err"
    [[ ! -s $work/err ]]
    cmp "$work/iset-expected" "$work/iset-actual"
    streams=$((streams+1)); operations=$((operations+count))
done < "$root/compiler/tests/fixtures/interval-set.cases"
[[ $streams == 7 && $operations == 3914 ]]
printf '%s\n' 'PASS: canonical half-open interval set signed endpoints, touch/merge/split, full-region overlap-safe shifts and capacity refusals, 3914 independent operations and 26 exact invalid calls.'


# Independent bounded indexed min/max priority queue, compiled separately.
cat "$root/stdlib/native/io.insi" "$root/stdlib/collections/indexed_queue.insi" "$root/compiler/tests/indexed-queue-suite.insi" | "${compiler[@]}" > "$work/ipq-suite"
cat "$root/stdlib/collections/indexed_queue.insi" "$root/compiler/tests/indexed-queue-errors.insi" | "${compiler[@]}" > "$work/ipq-errors"
chmod 700 "$work/ipq-suite" "$work/ipq-errors"
run "$work/ipq-suite" < /dev/null | cmp - <(printf 'Indexed queue checks passed\n')
for case in {A..Z} {a..j}; do
    case $case in
        A|B|C|D) expected='Invalid indexed queue domain.';;
        E|F|G|H|I|L|M) expected='Invalid indexed queue region.';;
        J|K|N|O) expected='Invalid indexed queue mode.';;
        P|Q) expected='Invalid indexed queue size.';;
        R|S|T|U) expected='Indexed queue key outside domain.';;
        V) expected='Indexed queue key is absent.';;
        W|X|Y) expected='Empty indexed queue.';;
        Z|a|b|c|d|e|f|j) expected='Invalid indexed queue position.';;
        g|h|i) expected='Invalid indexed queue order.';;
    esac
    rc=0
    printf '%s' "$case" | run "$work/ipq-errors" > "$work/out" 2> "$work/err" || rc=$?
    [[ $rc == 2 && ! -s $work/out ]]
    printf '%s\n' "$expected" | cmp - "$work/err"
done
printf '%s\n' 'PASS: indexed queue min/max, signed extrema, 8192 seeded reference operations, full dense capacity, adjacent guards, stable ties, 36 exact refusals.'

# Independent bounded nonnegative shortest paths, compiled separately.
cat "$root/stdlib/native/io.insi" "$root/stdlib/collections/indexed_queue.insi" "$root/stdlib/collections/shortest_path.insi" "$root/compiler/tests/shortest-path-suite.insi" | "${compiler[@]}" > "$work/sp-suite"
cat "$root/stdlib/collections/indexed_queue.insi" "$root/stdlib/collections/shortest_path.insi" "$root/compiler/tests/shortest-path-errors.insi" | "${compiler[@]}" > "$work/sp-errors"
chmod 700 "$work/sp-suite" "$work/sp-errors"
run "$work/sp-suite" < /dev/null | cmp - <(printf 'Shortest path checks passed\n')
for case in {A..Z} {a..l}; do
    case $case in
        A|B|C|D) expected='Invalid shortest path vertex count.';;
        E|F|G) expected='Invalid shortest path edge count.';;
        H) expected='Shortest path capacity exceeds scratch.';;
        I|J|K|L) expected='Invalid shortest path region.';;
        M|N) expected='Overlapping shortest path regions.';;
        O|P|Q|e|l) expected='Shortest path vertex outside domain.';;
        R|S|T|U) expected='Invalid shortest path offsets.';;
        V|W|X) expected='Invalid shortest path destination.';;
        Y|Z) expected='Negative shortest path weight.';;
        a|b|c|d|f|g|h|i|j|k) expected='Invalid shortest path result.';;
    esac
    rc=0
    printf '%s' "$case" | run "$work/sp-errors" > "$work/out" 2> "$work/err" || rc=$?
    [[ $rc == 2 && ! -s $work/out ]]
    printf '%s\n' "$expected" | cmp - "$work/err"
done
printf '%s\n' 'PASS: nonnegative shortest paths, 352 independently seeded all-source solves and 3872 vertex observations, path witnesses, overflow-only reachability, maximum capacity, immutable inputs and 38 exact refusals.'
