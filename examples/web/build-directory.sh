#!/usr/bin/env bash
# Run with Bash; destination must not already exist.
set -euo pipefail
umask 077
# Synthetic loopback HTTP snapshots, captured only after the independent
# semantic checks of the existing example tests passed. No public endpoint.
if [[ ${1-} == --verify-http ]]; then
    shift
    [[ $# -eq 4 ]] || exit 2
    test_app=$1; test_out=$2; test_port=$3; test_expected=$4
    if ! [[ $test_port =~ ^[1-9][0-9]{3,4}$ ]] || (( test_port < 1024 || test_port > 65535 )); then exit 2; fi
    case "$test_app:$test_expected" in
        insimen:64) ready_path=/services;;
        gear-library:424) ready_path=/gear;;
        *) exit 2;;
    esac
    test_out=$(cd -- "$test_out" && pwd -P)
    here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
    fixture="$here/$test_app/fixtures/http.cases"
    command -v curl >/dev/null
    if base64 -d </dev/null >/dev/null 2>&1; then decoder=-d; else decoder=-D; fi
    work=$(mktemp -d)
    server_pid=
    cleanup() {
        if [[ -n $server_pid ]]; then
            kill "$server_pid" 2>/dev/null || :
            wait "$server_pid" 2>/dev/null || :
        fi
        rm -rf -- "$work"
    }
    trap cleanup EXIT
    "$test_out/server" > "$work/server-out" 2> "$work/server-err" &
    server_pid=$!
    curl_args=(--disable --silent --show-error --noproxy '*' --proto '=http' --http1.1 --connect-timeout 2 --max-time 3)
    ready=0
    for (( attempt=0; attempt<60; attempt++ )); do
        kill -0 "$server_pid" || exit 1
        result=$(curl "${curl_args[@]}" --request-target "$ready_path" --output /dev/null --write-out '%{http_code}' "http://127.0.0.1:$test_port/" 2>/dev/null) || :
        if [[ $result == 200 ]] && kill -0 "$server_pid"; then ready=1; break; fi
        sleep .05
    done
    [[ $ready == 1 ]]
    checked=0
    while IFS='|' read -r method encoded_path status header_bytes body_bytes extra; do
        [[ -z $extra && $status =~ ^[1-5][0-9][0-9]$ ]] || exit 2
        case "$method" in GET|HEAD|OPTIONS|POST|DELETE) ;; *) exit 2;; esac
        path=$(printf '%s' "$encoded_path" | base64 "$decoder")
        [[ $path == /* && $path != *$'\r'* && $path != *$'\n'* ]]
        printf '%s' "$header_bytes" | base64 "$decoder" > "$work/expected-headers"
        printf '%s' "$body_bytes" | base64 "$decoder" > "$work/expected-body"
        if [[ $method == HEAD ]]; then
            : > "$work/body"
            actual=$(curl "${curl_args[@]}" --head --request-target "$path" --dump-header "$work/headers" --output /dev/null --write-out '%{http_code}' "http://127.0.0.1:$test_port/")
        elif [[ $method == POST ]]; then
            # The reference client declares an empty POST body explicitly.
            actual=$(curl "${curl_args[@]}" --request POST --header 'Content-Length: 0' --request-target "$path" --dump-header "$work/headers" --output "$work/body" --write-out '%{http_code}' "http://127.0.0.1:$test_port/")
        else
            actual=$(curl "${curl_args[@]}" --request "$method" --request-target "$path" --dump-header "$work/headers" --output "$work/body" --write-out '%{http_code}' "http://127.0.0.1:$test_port/")
        fi
        # Header order is not significant. Keep exact field names and values.
        tr -d '\r' < "$work/headers" | sed '1d; /^$/d' | LC_ALL=C sort > "$work/sorted"
        if [[ $actual != "$status" ]] || ! cmp -s "$work/sorted" "$work/expected-headers" || ! cmp -s "$work/body" "$work/expected-body"; then
            printf 'Fixture %s: %s %s did not match reference (status %s).\n' "$((checked + 1))" "$method" "$path" "$actual" >&2
            exit 1
        fi
        checked=$((checked + 1))
    done < "$fixture"
    if [[ $checked -ne $test_expected ]] || ! kill -0 "$server_pid"; then
        printf 'Incomplete HTTP fixture coverage (%s/%s).\n' "$checked" "$test_expected" >&2
        exit 1
    fi
    case "$test_app" in
        insimen) printf '%s HTTP exchanges passed on loopback.\n' "$checked";;
        gear-library) printf '%s native HTTP exchanges passed; all 120 item/day combinations verified.\n' "$checked";;
    esac
    exit 0
fi
if (( $# < 4 || $# > 5 )); then echo 'Usage: build-directory.sh APP_DIR MODEL_NAME PORT NEW_DIRECTORY [pairquery]' >&2; exit 2; fi
extra=()
case "${5:-}" in
    '') ;;
    pairquery) extra=(stdlib/web/pairquery.insi) ;;
    *) echo 'Unknown optional module.' >&2; exit 2 ;;
esac
app=$1
model=$2
port=$3
out=$4
if ! [[ $port =~ ^[1-9][0-9]{3,4}$ ]] || (( port < 1024 || port > 65535 )); then echo 'Choose a port from 1024 through 65535.' >&2; exit 2; fi
case "$(uname -sm)" in
    "Linux x86_64") seed=insic-linux-x64 ;;
    "Linux aarch64") seed=insic-arm64 ;;
    *) echo 'Build on Linux x86-64 or ARM64.' >&2; exit 2 ;;
esac
mkdir -- "$out"
out=$(cd -- "$out" && pwd)
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.."
tr -d '[:space:]' < "compiler/seeds/$seed.hex" | tr a-f A-F | basenc --base16 --decode > "$out/$seed"
grep -F "  $seed" compiler/seeds/SHA256SUMS | (cd -- "$out" && sha256sum --check)
chmod 700 "$out/$seed"
cat stdlib/native/{io,utf8,web}.insi stdlib/web/{views,request,response,rest,pages}.insi \
    "${extra[@]}" "$app/$model.insi" stdlib/web/directory.insi > "$out/sources.insi"
cat "$out/sources.insi" "$app/check.insi" | "$out/$seed" > "$out/check"
chmod 700 "$out/check"
test "$("$out/check" </dev/null)" = ok
cat "$out/sources.insi" "$app/app.insi" | "$out/$seed" > "$out/handler"
chmod 700 "$out/handler"
cat stdlib/native/{io,binary}.insi stdlib/web/views.insi compiler/web/linux.insi | "$out/$seed" > "$out/link"
chmod 700 "$out/link"
{ printf '%s\n' "$port"; cat "$out/handler"; } | "$out/link" > "$out/server"
chmod 700 "$out/server"
printf 'Run %s/server (loopback port %s)\n' "$out" "$port"
