#!/usr/bin/env bash
# Exercise fresh catalog processes with a complete stale append, torn
# appends and a damaged parent record. No production data or network.
set -euo pipefail
export LC_ALL=C
umask 077
[[ ( $# == 1 || $# == 2 ) && -f $1 && -x $1 ]] || { printf 'usage: test-db-lineage.sh CATALOG [LINEAGE]\n' >&2; exit 2; }
catalog=$1
case "$catalog" in /*) ;; *) catalog="$PWD/$catalog";; esac
lineage=${2:-}
if [[ -n $lineage ]]; then
    [[ -f $lineage && -x $lineage ]] || exit 2
    case "$lineage" in /*) ;; *) lineage="$PWD/$lineage";; esac
fi
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"

reject() {
    local command=$1 file=$2 status=0
    printf '%s\n' "$command" | "$catalog" 3<"$file" 4>refused-copy >refused 2>reason || status=$?
    test "$status" = 2
    test ! -s refused
    test ! -s refused-copy
}

recover() {
    local file=$1 size=$2 expected=$3
    cp "$file" unchanged
    printf 'restore %s\n' "$size" | "$catalog" 3<"$file" 4>restored | grep -Fx "$size"
    cmp "$file" unchanged
    cmp restored "$expected"
    printf 'check\n' | "$catalog" 3<restored | grep -Fx "2 1 $size"
    printf 'get order:k\n' | "$catalog" 3<restored | cmp - <(printf 'two!')
}

# Make two different committed generations with byte-identical *length*.
# Compaction preserves logical revisions but removes obsolete versions.
printf 'init\n' | "$catalog" >base
printf 'edit 0\nput 0 order:k 4\none!\nend\n' | "$catalog" 3<base >delta
cat base delta >first
printf 'edit 1\nput 1 order:k 4\ntwo!\nend\n' | "$catalog" 3<first >delta
cat first delta >second
printf 'compact\n' | "$catalog" 3<first 4>compact1 >/dev/null
printf 'compact\n' | "$catalog" 3<second 4>compact2 >/dev/null
good=$(wc -c <compact2 | tr -d ' ')
test "$(wc -c <compact1 | tr -d ' ')" = "$good"
printf 'head\n' | "$catalog" 3<compact1 | grep -Fx "1 1 $good"
printf 'head\n' | "$catalog" 3<compact2 | grep -Fx "2 1 $good"

# A complete, checksummed delta prepared on revision 1 cannot be applied
# on revision 2 solely because the physical file length happens to match.
printf 'edit 1\nput 1 order:k 4\nnew!\nend\n' | "$catalog" 3<compact1 >stale
cat compact2 stale >mixed
cp mixed mixed-before
for op in head check 'get order:k' compact; do
    reject "$op" mixed
    grep -Fx 'Catalog parent commit mismatch.' reason
done
reject "restore $(wc -c <mixed | tr -d ' ')" mixed
grep -Fx 'Catalog parent commit mismatch.' reason
cmp mixed mixed-before
recover mixed "$good" compact2

# A proper continuation is accepted across process restarts.
printf 'edit 2\nput 2 order:k 4\nnext\nend\n' | "$catalog" 3<compact2 >valid-delta
cat compact2 valid-delta >current
total=$(wc -c <current | tr -d ' ')
printf 'check\n' | "$catalog" 3<current | grep -Fx "3 1 $total"
printf 'get order:k\n' | "$catalog" 3<current | cmp - <(printf next)

# Tear writes at representative payload, directory and trailer offsets.
delta=$(wc -c <valid-delta | tr -d ' ')
payload=$((delta - 1648))
for cut in 1 7 8 31 32 "$payload" "$((payload+1))" "$((payload+528))" "$((delta-64))" "$((delta-63))" "$((delta-8))" "$((delta-1))"; do
    { cat compact2; head -c "$cut" valid-delta; } >torn
    reject check torn
    recover torn "$good" compact2
done

# The current trailer and all live rows still validate, but a damaged
# immediate parent checksum must be detected rather than ignored.
cp current damaged
printf '\377' | dd of=damaged bs=1 seek=$((good-1)) conv=notrunc 2>/dev/null
cp damaged damaged-before
reject check damaged
grep -Fx 'Catalog parent commit mismatch.' reason
reject compact damaged
cmp damaged damaged-before
printf '%s\n' 'PASS: stale equal-length delta, valid restart, 12 torn-write boundaries, known-good recovery, parent checksum refusal.'


# Optional new native read-only audit. Preserve the old catalog checks above.
if [[ -n $lineage ]]; then
    le_word() {
        local hex i
        printf -v hex '%016x' "$1"
        for ((i=14;i>=0;i-=2)); do printf '%b' "\\x${hex:i:2}"; done
    }
    printf 'untouched output descriptor\000\377' > canary
    cp canary canary-original
    checks=0
    lineage_check() {
        local expected_status=$1 file=$2 size=$3 limit=$4 expected=$5 status=0
        cp "$file" lineage-original
        { le_word "$size"; le_word "$limit"; } |
            "$lineage" 3<"$file" 4<>canary >lineage-output 2>lineage-error || status=$?
        test "$status" = "$expected_status"
        if [[ $status == 0 ]]; then
            printf '%s\n' "$expected" | cmp - lineage-output
            test ! -s lineage-error
        else
            printf '%s\n' "$expected" | cmp - lineage-error
            test ! -s lineage-output
        fi
        cmp "$file" lineage-original
        cmp canary canary-original
        checks=$((checks+1))
    }
    lineage_check 0 base 64 1 0
    lineage_check 0 compact2 "$good" 1 2
    lineage_check 0 current "$total" 2 2
    lineage_check 2 current "$total" 1 'Catalog history limit exhausted.'
    for limit in 0 -1 4097 -9223372036854775808 9223372036854775807; do
        lineage_check 2 current "$total" "$limit" 'Invalid catalog history limit.'
    done
    for size in 0 63 -1 "$((total+8))" "$((total-1))" 9223372036854775807; do
        lineage_check 2 current "$size" 2 'Invalid catalog file size.'
    done
    # A third append on the original chain leaves commit 1 more than one
    # record behind the head. Old reachable validation deliberately passes.
    printf 'edit 2\nput 2 order:k 4\nnext\nend\n' | "$catalog" 3<second >history-delta
    cat second history-delta >history
    history_size=$(wc -c <history | tr -d ' ')
    first_size=$(wc -c <first | tr -d ' ')
    lineage_check 0 history "$history_size" 4 0
    lineage_check 2 history "$history_size" 3 'Catalog history limit exhausted.'
    cp history old-damaged
    printf '\377' | dd of=old-damaged bs=1 seek=$((first_size-1)) conv=notrunc 2>/dev/null
    printf 'head\n' | "$catalog" 3<old-damaged | grep -Fx "3 1 $history_size"
    printf 'check\n' | "$catalog" 3<old-damaged | grep -Fx "3 1 $history_size"
    lineage_check 2 old-damaged "$history_size" 4 'Catalog history commit mismatch.'
    # A recorded intact boundary may precede an interrupted append.
    for cut in 1 32 "$payload" "$((delta-64))" "$((delta-1))"; do
        { cat compact2; head -c "$cut" valid-delta; } >history-torn
        torn_size=$(wc -c <history-torn | tr -d ' ')
        lineage_check 0 history-torn "$good" 1 2
        if (( torn_size % 8 )); then
            lineage_check 2 history-torn "$torn_size" 2 'Invalid catalog file size.'
        else
            lineage_check 2 history-torn "$torn_size" 2 'Invalid catalog commit record.'
        fi
    done
    # Real maximum-size chain: use the ordinary transaction command, not
    # fabricated trailers. Each append is only to this private fixture.
    cp history deep-history
    for ((epoch=3;epoch<4096;epoch++)); do
        printf 'edit %d\nput %d order:k 4\nnext\nend\n' "$epoch" "$epoch" |
            "$catalog" 3<deep-history >history-delta
        cat history-delta >>deep-history
        if (( epoch == 4094 )); then maximum_size=$(wc -c <deep-history | tr -d ' '); fi
    done
    deep_size=$(wc -c <deep-history | tr -d ' ')
    lineage_check 0 deep-history "$maximum_size" 4096 0
    lineage_check 2 deep-history "$deep_size" 4096 'Catalog history limit exhausted.'
    printf '%s\n' "PASS: $checks bounded read-only catalog history checks, old metadata, known boundary and exact depth."
fi
