#!/usr/bin/env bash
# A server input large enough to overflow the bounded call-fixup table.
set -euo pipefail
umask 077
[[ $# == 1 && -f $1 && -x $1 ]] || { echo 'usage: test-fixup-bound.sh SERVER_COMPILER' >&2; exit 2; }
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
group='(later(n)'
for ((i=1;i<16;i++)); do group+=' + later(n)'; done
group+=')'
expr=$group
for ((i=1;i<16;i++)); do expr+=" + $group"; done
{
    for ((i=0;i<185;i++)); do printf 'fn f%d(n)\n    %s\n' "$i" "$expr"; done
    printf 'fn later(n)\n    n\nfn main(n)\n    n\n'
} > "$work/source.insi"
status=0
"$1" < "$work/source.insi" > "$work/rejected" 2> "$work/error" || status=$?
test "$status" -eq 2
test ! -s "$work/rejected"
grep -E '^Insi E20 at byte [0-9]+: too many call fixups$' "$work/error"
printf '%s\n' 'PASS: relocation-table capacity fails before publishing output.'
