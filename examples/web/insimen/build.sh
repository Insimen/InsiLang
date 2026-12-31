#!/usr/bin/env bash
set -euo pipefail
if [[ ${1-} == --verify ]]; then
    [[ $# -eq 3 ]] || exit 2
    exec bash "$(dirname -- "${BASH_SOURCE[0]}")/../build-directory.sh" --verify-http insimen "$2" "$3" 64
fi
if [[ ${1-} == --verify-data ]]; then
    shift
    case $# in
        1) compiler=("$1"); runner=;;
        2) compiler=("$1" "$2"); runner=$1;;
        *) exit 2;;
    esac
    export LC_ALL=C NODE_NO_WARNINGS=1
    umask 077
    here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
    root=$(cd -- "$here/../../.." && pwd -P)
    fixtures="$here/fixtures/preflight"
    work=$(mktemp -d)
    trap 'rm -rf -- "$work"' EXIT
    build() {
        local model=$1 entry=$2 file
        {
            for file in "$root/stdlib/native/"{io,utf8,web}.insi "$root/stdlib/web/"{views,request,response,rest,pages}.insi "$model" "$root/stdlib/web/directory.insi" "$entry"; do
                cat "$file"
                printf '\n'
            done
        } | "${compiler[@]}" > "$work/check"
        chmod 700 "$work/check"
    }
    run() {
        if [[ -n $runner ]]; then "$runner" "$work/check"; else "$work/check"; fi
    }
    ordinary=0 budget=0
    while IFS='|' read -r name kind input extra; do
        [[ $name =~ ^[a-z0-9-]+$ && -z $extra ]] || exit 2
        build "$fixtures/$name.insi" "$here/check.insi"
        case "$input" in
            empty) : > "$work/input"; ordinary=$((ordinary + 1));;
            budget) cp "$fixtures/budget-input.txt" "$work/input"; budget=$((budget + 1));;
            *) exit 2;;
        esac
        status=0
        run < "$work/input" > "$work/actual" 2> "$work/stderr" || status=$?
        case "$kind" in
            ok) [[ $status -eq 0 ]]; printf ok | cmp - "$work/actual";;
            reject) [[ $status -eq 2 && ! -s $work/actual ]];;
            *) exit 2;;
        esac
    done < "$fixtures/cases.txt"
    [[ $ordinary -eq 11 && $budget -eq 2 ]]
    if base64 -d </dev/null >/dev/null 2>&1; then decoder=-d; else decoder=-D; fi
    build "$fixtures/empty.insi" "$here/app.insi"
    responses=0
    while IFS='|' read -r input expected extra; do
        [[ -z $extra && -n $input && -n $expected ]]
        printf '%s' "$input" | base64 "$decoder" > "$work/input"
        printf '%s' "$expected" | base64 "$decoder" > "$work/expected"
        run < "$work/input" > "$work/actual"
        cmp "$work/actual" "$work/expected"
        responses=$((responses + 1))
    done < "$fixtures/empty-representations.cases"
    [[ $responses -eq 2 ]]
    printf '%s\n' '11 compiled data preflights and 2 empty representations passed.' '2 worst-case output budget preflights passed.'
    exit 0
fi
if (( $# < 1 || $# > 2 )); then echo 'Usage: bash build.sh NEW_DIRECTORY [LOOPBACK_PORT]' >&2; exit 2; fi
exec bash "$(dirname -- "${BASH_SOURCE[0]}")/../build-directory.sh" examples/web/insimen services "${2:-38571}" "$1"
