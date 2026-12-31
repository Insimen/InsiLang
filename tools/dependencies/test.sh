#!/usr/bin/env bash
# Synthetic report QA; no network or user package data.
set -euo pipefail
export LC_ALL=C NODE_NO_WARNINGS=1
umask 077
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
[[ $# -le 1 ]] || { printf '%s\n' 'usage: test.sh [WASI_RUNNER]' >&2; exit 2; }
# Existing host adapter replays independent package snapshots as inert data.
decode_flag=-d
if ! base64 -d </dev/null >/dev/null 2>&1; then decode_flag=-D; fi
decode_fixture() {
    if [[ $1 == - ]]; then :; else printf '%s' "$1" | base64 "$decode_flag"; fi
}
fixture_text() {
    local destination=$1 encoded=$2 decoded
    IFS= read -r -d '' decoded < <(decode_fixture "$encoded" && printf '\0')
    printf -v "$destination" '%s' "$decoded"
}
safe_relative_fixture_path() {
    case $1 in ''|/*|..|../*|*/../*|*/..|.|./*|*/./*|*/.) return 1;; esac
}
# Restore only relative paths beneath the new synthetic package directory.
restore_report_tree() {
    local package=$1 data=$2 kind encoded_name payload extra name path target
    while IFS=$'\t' read -r kind encoded_name payload extra; do
        [[ -n $encoded_name && -n $payload && -z $extra ]]
        fixture_text name "$encoded_name"
        safe_relative_fixture_path "$name"
        path=$package/$name
        if [[ $name == */* ]]; then mkdir -p "$package/${name%/*}"; fi
        case $kind in
            D) [[ $payload == - && ! -L $path ]]; mkdir -p "$path";;
            F) [[ ! -e $path && ! -L $path ]]; decode_fixture "$payload" > "$path";;
            L) [[ ! -e $path && ! -L $path ]]; fixture_text target "$payload"
               # The admitted local test symlinks point only to sibling files.
               [[ -n $target && $target != */* && $target != .. && $target != . ]]
               ln -s "$target" "$path";;
            *) return 1;;
        esac
    done < "$data"
}
# Compare live paths, types, symlink identities and exact file content.
# NUL-delimited paths preserve the deliberately unusual synthetic names.
snapshot_report_tree() {
    local package=$1 path relative name payload kind target
    while IFS= read -r -d '' path; do
        relative=${path#"$package"/}
        name=$(printf '%s' "$relative" | base64 | tr -d '\n')
        if [[ -L $path ]]; then
            kind=L
            # Request raw target bytes on both BSD and GNU hosts; a trailing
            # LF can be part of the symlink target, not a line delimiter.
            IFS= read -r -d '' target < <(readlink -n "$path" && printf '\0')
            payload=$(printf '%s' "$target" | base64 | tr -d '\n')
        elif [[ -d $path ]]; then kind=D; payload=-
        elif [[ -f $path ]]; then kind=F; payload=$(base64 < "$path" | tr -d '\n')
        else return 1
        fi
        printf '%s\t%s\t%s\n' "$kind" "$name" "${payload:--}"
    done < <(find "$package" -mindepth 1 -print0) | sort
}
run_host_report() {
    local mode=$1 package=$2 argkind=$3 manifest=$4 operand
    case $mode in
        help) "$report_tool" --help; return;;
        unknown) "$report_tool" --unknown; return;;
        none) "$report_tool"; return;;
        json-empty) "$report_tool" --json; return;;
        json|text|default) ;;
        *) return 2;;
    esac
    case $argkind in absolute) operand=$package/$manifest;; relative) operand=$manifest;; *) return 2;; esac
    (
        if [[ $argkind == relative ]]; then cd "$package"; fi
        case $mode in
            json) "$report_tool" --json "$operand";;
            text) "$report_tool" --text "$operand";;
            default) "$report_tool" "$operand";;
        esac
    )
}
report_tool="$root/tools/dependencies/insi-deps"
report_work=$(mktemp -d)
trap 'rm -rf -- "$report_work"' EXIT
report_count=0; report_valid=0; report_refused=0; alias_checked=0
exec 4< "$root/tools/dependencies/report-conformance.tsv"
IFS= read -r report_header <&4
[[ $report_header == $'ordinal\tmode\tscope\targument_kind\targument_base64\texit\tstdout_base64\tstderr_token_base64\tsnapshot_base64' ]]
while IFS=$'\t' read -r ordinal mode scope argkind argument expected wantout error_token snapshot extra <&4; do
    report_count=$((report_count+1))
    [[ $ordinal == "$report_count" && ( $expected == 0 || $expected == 2 ) && -n $argument && -n $wantout && -n $error_token && -n $snapshot && -z $extra ]]
    fixture_text manifest "$argument"
    package=
    if [[ $scope != - ]]; then
        case $scope in base|dag|only|invalid|many|'relocated package') ;; *) exit 2;; esac
        safe_relative_fixture_path "$manifest"
        package="$report_work/case-$ordinal/$scope"
        mkdir -p "$report_work/case-$ordinal"
        decode_fixture "$snapshot" > "$report_work/tree"
        if [[ $scope == 'relocated package' ]]; then
            # Real relocation of the original package, rather than rebuilding it.
            test -d "$report_work/original-base"
            cp -R "$report_work/original-base" "$package"
        else
            mkdir "$package"
            restore_report_tree "$package" "$report_work/tree"
        fi
        snapshot_report_tree "$package" > "$report_work/actual-tree"
        cmp "$report_work/actual-tree" "$report_work/tree"
    else
        [[ $snapshot == - && $argkind == - && $argument == - ]]
    fi
    decode_fixture "$wantout" > "$report_work/expected.out"
    status=0
    run_host_report "$mode" "$package" "$argkind" "$manifest" > "$report_work/report.out" 2> "$report_work/report.err" || status=$?
    if [[ $status != "$expected" ]] || ! cmp -s "$report_work/report.out" "$report_work/expected.out"; then
        printf 'Host report fixture %s mismatch (expected exit %s, got %s).\n' "$ordinal" "$expected" "$status" >&2
        exit 1
    fi
    if [[ $status == 0 ]]; then
        report_valid=$((report_valid+1)); test ! -s "$report_work/report.err"
        if [[ $scope == base && $mode == json && ! -e $report_work/original-base ]]; then
            cp -R "$package" "$report_work/original-base"
        fi
        # Preserve the original macOS physical/alias path cases.
        if [[ $(uname -s) == Darwin && $scope == base && $mode == json && $alias_checked == 0 ]]; then
            physical="$(cd "$package" && pwd -P)/$manifest"
            case $physical in
                /private/tmp/*|/private/var/*)
                    alias_path=${physical#/private}
                    for path in "$alias_path" "$physical"; do
                        "$report_tool" --json "$path" > "$report_work/alias.out" 2> "$report_work/alias.err"
                        cmp "$report_work/alias.out" "$report_work/expected.out"
                        test ! -s "$report_work/alias.err"
                    done;;
            esac
            alias_checked=1
        fi
    else
        report_refused=$((report_refused+1)); test -s "$report_work/report.err"
        if [[ $error_token != - ]]; then
            fixture_text token "$error_token"
            grep -Fq -- "$token" "$report_work/report.err"
        fi
    fi
    if [[ -n $package ]]; then
        snapshot_report_tree "$package" > "$report_work/actual-tree"
        cmp "$report_work/actual-tree" "$report_work/tree"
        # Remove only the complete synthetic case after proving immutability.
        rm -rf -- "$report_work/case-$ordinal"
    fi
done
exec 4<&-
[[ $report_valid == 31 && $report_refused == 30 && $report_count == 61 ]]
printf '%s\n' 'PASS: 31 exact reports and 30 refusals, five targets, 20 DAGs, real relocation, graph-only scope and unchanged synthetic package trees.'
if [[ $# == 0 ]]; then exit 0; fi
work=$(mktemp -d); trap 'rm -rf -- "$work" "$report_work"' EXIT
runner=$1
name=insic.wasm
if [[ $(uname -sm) == 'Darwin arm64' ]]; then
    /usr/bin/xxd -r -p "$root/compiler/seeds/$name.hex" > "$work/$name"
    actual=$(/usr/bin/shasum -a 256 < "$work/$name")
else
    tr a-f A-F < "$root/compiler/seeds/$name.hex" | basenc --base16 --decode > "$work/$name"
    actual=$(sha256sum < "$work/$name")
fi
expected=$(awk -v name="$name" '$2 == name {print $1}' "$root/compiler/seeds/SHA256SUMS")
[[ $expected =~ ^[a-f0-9]{64}$ && $actual == "$expected  -" ]]
printf '%s\n' "$name: OK"
[[ $(grep -xc 'fn main(n)' "$root/compiler/modules/graph.insi") == 1 ]]
sed 's/^fn main(n)$/fn graph_plan(n)/' "$root/compiler/modules/graph.insi" > "$work/helpers"
cat "$root/stdlib/native/io.insi" "$root/compiler/modules/package.insi" | "$runner" "$work/$name" > "$work/plan-reader"
for tool in role graph; do
    cat "$root/stdlib/native/io.insi" "$work/helpers" "$root/tools/dependencies/$tool.insi" | "$runner" "$work/$name" > "$work/$tool"
done
cat "$root/stdlib/native/"{io,utf8,utf8_text,web}.insi "$root/tools/dependencies/report.insi" | "$runner" "$work/$name" > "$work/render"
fixture="$root/tools/dependencies/workers-conformance.tsv"
# Replay independently verified inert test records, not executable fixtures.
count=0; valid=0; refused=0
exec 3< "$fixture"
IFS= read -r header <&3
[[ $header == $'ordinal\ttool\texit\tinput_base64\tstdout_base64\tstderr_base64' ]]
while IFS=$'\t' read -r ordinal tool expected input wantout wanterr extra <&3; do
    count=$((count+1))
    [[ $ordinal == "$count" && ( $expected == 0 || $expected == 2 ) && -n $input && -n $wantout && -n $wanterr && -z $extra ]]
    case $tool in plan-reader|role|graph|render) ;; *) exit 2;; esac
    decode_fixture "$input" > "$work/fixture.in"
    decode_fixture "$wantout" > "$work/fixture.expected.out"
    decode_fixture "$wanterr" > "$work/fixture.expected.err"
    status=0
    if [[ -n $runner ]]; then
        "$runner" "$work/$tool" < "$work/fixture.in" > "$work/fixture.out" 2> "$work/fixture.err" || status=$?
    else
        "$work/$tool" < "$work/fixture.in" > "$work/fixture.out" 2> "$work/fixture.err" || status=$?
    fi
    if [[ $status != "$expected" ]] || ! cmp -s "$work/fixture.out" "$work/fixture.expected.out" || ! cmp -s "$work/fixture.err" "$work/fixture.expected.err"; then
        printf 'Fixture %s mismatch for %s (expected exit %s, got %s).\n' "$ordinal" "$tool" "$expected" "$status" >&2
        exit 1
    fi
    if [[ $status == 0 ]]; then valid=$((valid+1)); else refused=$((refused+1)); fi
done
exec 3<&-
[[ $valid == 7 && $refused == 10 && $count == 17 ]]
printf 'PASS: %s exact successful worker calls, %s precise worker refusals.\n' "$valid" "$refused"
printf "%s\n" "PASS: WASI manifest, role, real graph planner, text/JSON renderer and internal-record refusal."
