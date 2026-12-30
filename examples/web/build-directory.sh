#!/usr/bin/env bash
# Run with Bash; destination must not already exist.
set -euo pipefail
umask 077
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
