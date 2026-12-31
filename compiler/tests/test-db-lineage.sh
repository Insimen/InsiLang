#!/usr/bin/env bash
# Exercise fresh catalog processes with a complete stale append, torn
# appends and a damaged parent record. No production data or network.
set -euo pipefail
export LC_ALL=C
umask 077
[[ $# == 1 && -f $1 && -x $1 ]] || { printf 'usage: test-db-lineage.sh CATALOG\n' >&2; exit 2; }
catalog=$1
case "$catalog" in /*) ;; *) catalog="$PWD/$catalog";; esac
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
