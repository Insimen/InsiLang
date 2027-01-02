#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C NODE_NO_WARNINGS=1
umask 077
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
root=$(cd -- "$here/../.." && pwd -P)
work=$(mktemp -d "${TMPDIR:-/tmp}/insi-cooperative.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
# Replay reference transcripts as inert bytes. This mode is shared by the
# other cooperative tests; the actual scheduler and guard tests are InsiLang.
replay() {
    local fixture=$1 expected_count=$2 expected_cases=$3 label=$4
    shift 4
    local decoder
    if base64 -d </dev/null >/dev/null 2>&1; then decoder=-d; else decoder=-D; fi
    local index count input expected extra seen=0 checked=0 status=0
    while IFS='|' read -r index count input expected extra; do
        seen=$((seen + 1))
        if [[ $index != "$seen" || ! $count =~ ^[1-9][0-9]{0,5}$ || -n $extra || -z $input || -z $expected ]]; then
            printf '%s\n' "$label: malformed transcript $seen" >&2
            return 2
        fi
        printf '%s' "$input" | base64 "$decoder" > "$work/input"
        printf '%s' "$expected" | base64 "$decoder" > "$work/expected"
        if [[ $(wc -c < "$work/input") -ne $((25 * count)) || $(wc -l < "$work/expected") -ne $count ]]; then
            printf '%s\n' "$label: wrong reference operation count in transcript $seen" >&2
            return 2
        fi
        status=0
        "$@" < "$work/input" > "$work/actual" 2> "$work/stderr" || status=$?
        if [[ $status -ne 0 || -s $work/stderr ]] || ! cmp -s "$work/actual" "$work/expected"; then
            printf '%s\n' "$label: transcript $seen differs from independent reference (status $status)" >&2
            return 1
        fi
        checked=$((checked + count))
    done < "$fixture"
    if [[ $checked -ne $expected_count || $seen -ne $expected_cases ]]; then
        printf '%s\n' "$label: incomplete fixture coverage ($checked operations/$seen transcripts)" >&2
        return 1
    fi
    printf 'PASS: %s independent %s operations across %s transcripts.\n' "$checked" "$label" "$seen"
}
if [[ ${1-} == --replay ]]; then
    shift
    [[ $# == 5 || $# == 6 ]] || exit 2
    replay "$@"
    exit 0
fi
case $# in
    1) compiler=("$1"); runner=;;
    2) compiler=("$1" "$2"); runner=$1;;
    *) exit 2;;
esac
for test in cooperative-oracle-driver cooperative-guards; do
    cat "$root/stdlib/native/"{io,binary}.insi "$root/stdlib/compute/cooperative.insi" "$here/$test.insi" | "${compiler[@]}" > "$work/$test"
    chmod 700 "$work/$test"
done
run() {
    if [[ -n $runner ]]; then "$runner" "$1"; else "$1"; fi
}
run "$work/cooperative-guards" </dev/null | cmp - <(printf A)
if [[ -n $runner ]]; then
    replay "$here/cooperative-fixtures/cooperative.cases" 24481 27 scheduler "$runner" "$work/cooperative-oracle-driver"
else
    replay "$here/cooperative-fixtures/cooperative.cases" 24481 27 scheduler "$work/cooperative-oracle-driver"
fi
# The portable channel is a separate pure module. Keep the original
# scheduler corpus above, and run channel guards/replay in the same gate.
cat "$root/stdlib/native/"{io,binary}.insi "$root/stdlib/compute/cooperative-channel.insi" "$here/cooperative-channel-driver.insi" | "${compiler[@]}" > "$work/channel-driver"
cat "$root/stdlib/native/io.insi" "$root/stdlib/compute/"{cooperative,cooperative-channel}.insi "$here/cooperative-channel-guards.insi" | "${compiler[@]}" > "$work/channel-guards"
chmod 700 "$work/channel-driver" "$work/channel-guards"
run "$work/channel-guards" </dev/null | cmp - <(printf A)
if [[ -n $runner ]]; then
    replay "$here/cooperative-fixtures/cooperative-channel.cases" 2596 4 cooperative-channel "$runner" "$work/channel-driver"
else
    replay "$here/cooperative-fixtures/cooperative-channel.cases" 2596 4 cooperative-channel "$work/channel-driver"
fi
# Wait bridge uses both existing portable modules; retain all prior checks.
cat "$root/stdlib/native/"{io,binary}.insi "$root/stdlib/compute/"{cooperative,cooperative-channel,cooperative-wait}.insi "$here/cooperative-wait-driver.insi" | "${compiler[@]}" > "$work/wait-driver"
cat "$root/stdlib/native/io.insi" "$root/stdlib/compute/"{cooperative,cooperative-channel,cooperative-wait}.insi "$here/cooperative-wait-guards.insi" | "${compiler[@]}" > "$work/wait-guards"
chmod 700 "$work/wait-driver" "$work/wait-guards"
run "$work/wait-guards" </dev/null | cmp - <(printf A)
if [[ -n $runner ]]; then
    replay "$here/cooperative-fixtures/cooperative-wait.cases" 9591 10 cooperative-wait "$runner" "$work/wait-driver"
else
    replay "$here/cooperative-fixtures/cooperative-wait.cases" 9591 10 cooperative-wait "$work/wait-driver"
fi
