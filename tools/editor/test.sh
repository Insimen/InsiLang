#!/usr/bin/env bash
# Verify synthetic worker lifecycle under native or WASI, plus native stdio.
set -euo pipefail
export LC_ALL=C NODE_NO_WARNINGS=1
umask 077
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
case $# in
    1) compiler=("$1"); runner=;;
    2) compiler=("$1" "$2"); runner=$1;;
    *) exit 2;;
esac
common=("$root/stdlib/native/io.insi" "$root/stdlib/native/utf8.insi" "$root/stdlib/native/utf8_text.insi" "$root/stdlib/native/web.insi" "$root/stdlib/web/views.insi" "$root/stdlib/json/parse.insi" "$root/stdlib/json/query.insi")
for worker in request diagnostic symbols format-result; do
    case $worker in
        request) modules=("$root/stdlib/editor/lsp-frame.insi");;
        diagnostic) modules=("$root/stdlib/editor/lsp-position.insi");;
        symbols|format-result) modules=("$root/stdlib/editor/lsp-position.insi");;
    esac
    cat "${common[@]}" "${modules[@]}" "$root/tools/editor/protocol.insi" "$root/tools/editor/$worker.insi" | "${compiler[@]}" > "$work/$worker"
    chmod 700 "$work/$worker"
done
# The original independent oracle validated the entire transcript before
# it was frozen as data. Compiler success means nonempty output, because
# machine code is target-specific; generated document binaries never run.
# Six fields: target, exit status, stdout mode, then gzip/base64 stdin,
# expected stdout, expected stderr. The four compiled guests are InsiLang.
if printf '' | base64 -d >/dev/null 2>&1; then decode=-d; else decode=-D; fi
if command -v timeout >/dev/null 2>&1; then timer_tool=timeout
elif command -v gtimeout >/dev/null 2>&1; then timer_tool=gtimeout
else timer_tool=
fi
deadline() {
    if [[ -n $timer_tool ]]; then
        "$timer_tool" 30 "$@"
    else
        # Portable Bash worker-only fallback. The watchdog is a timed
        # built-in FIFO read, not a sleeper that can be orphaned.
        local guest timer status=0 fifo="$work/deadline"
        mkfifo "$fifo"
        "$@" <&0 &
        guest=$!
        (
            if ! IFS= read -r -t 30 token < "$fifo"; then
                kill -KILL "$guest" 2>/dev/null || :
            fi
        ) >/dev/null 2>&1 &
        timer=$!
        exec 9> "$fifo"
        wait "$guest" || status=$?
        kill -TERM "$timer" 2>/dev/null || :
        wait "$timer" 2>/dev/null || :
        exec 9>&-
        rm -f "$fifo"
        return "$status"
    fi
}
replay() {
    local fixtures=$1 lane=$2 total=$3 admitted=$4 refused=$5
    local target status mode payload expected stderr rc batches=0 ok=0 rejected=0
    local command
    while IFS=$'\t' read -r target status mode payload expected stderr; do
        batches=$((batches+1))
        case $target in
            compiler)
                [[ $lane == workers ]]
                command=("${compiler[@]}")
                ;;
            request|diagnostic|symbols|format-result)
                [[ $lane == workers ]]
                if [[ -n $runner ]]; then command=("$runner" "$work/$target")
                else command=("$work/$target")
                fi
                ;;
            stdio)
                [[ $lane == stdio && -z $runner ]]
                # The verified compiler is the single native compiler argument.
                command=("$root/tools/editor/insi-editor" "${compiler[0]}")
                ;;
            *) printf 'Unexpected fixture target at batch %s\n' "$batches" >&2; exit 2 ;;
        esac
        printf '%s' "$payload" | base64 "$decode" | gzip -dc > "$work/input"
        printf '%s' "$expected" | base64 "$decode" | gzip -dc > "$work/expected"
        printf '%s' "$stderr" | base64 "$decode" | gzip -dc > "$work/expected-stderr"
        rc=0
        deadline "${command[@]}" < "$work/input" > "$work/actual" 2> "$work/stderr" || rc=$?
        if [[ $rc != "$status" ]] || ! cmp -s "$work/stderr" "$work/expected-stderr"; then
            printf 'Editor fixture status/stderr differs at %s batch %s (expected %s, got %s)\n' "$lane" "$batches" "$status" "$rc" >&2
            exit 1
        fi
        case $mode in
            exact)
                if ! cmp -s "$work/actual" "$work/expected"; then
                    printf 'Editor fixture stdout differs at %s batch %s\n' "$lane" "$batches" >&2; exit 1
                fi
                ;;
            nonempty) [[ $target == compiler && $rc == 0 && -s "$work/actual" && ! -s "$work/expected" ]];;
            *) printf 'Invalid fixture stdout mode at batch %s\n' "$batches" >&2; exit 2 ;;
        esac
        case $rc in
            0) ok=$((ok+1));;
            2) rejected=$((rejected+1));;
            *) exit 2;;
        esac
    done < "$fixtures"
    [[ $batches -eq $total && $ok -eq $admitted && $rejected -eq $refused ]]
}
replay "$root/tools/editor/worker-fixtures.records" workers 220 196 24
printf '%s\n' 'PASS: exact request/diagnostic worker lifecycle, bounded Unicode document symbols, folding ranges, lexical hovers, bounded completion and text highlights, formatting request/result bounds, grammar forms, range, refusal and real compiler correction.'
if [[ -z $runner ]]; then
    replay "$root/tools/editor/stdio-fixtures.records" stdio 11 6 5
    printf '%s\n' 'PASS: real native stdio session with byte-counted responses, retained-buffer symbols, folding, hover, completion, highlights and verified formatting, stale-version suppression and close clearing.'
fi
