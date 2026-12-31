#!/usr/bin/env bash
# Build evidence only: never downloads, installs, signs, or publishes.
set -euo pipefail
export LC_ALL=C
umask 077

usage() {
    printf '%s\n' 'Usage: bash tools/release/check.sh [--require-wasi] [--out NEW_DIRECTORY]' \
        'Linux x86-64 or ARM64, Bash and GNU coreutils. Run from any directory.' \
        'Optional: set INSI_WASI_RUNNER to a WASI Preview 1 command (one module argument).'
}
die() { printf 'release check: %s\n' "$*" >&2; exit 1; }
need_wasi=0
dest=''
while (($#)); do
    case "$1" in
        --help|-h) usage; exit 0 ;;
        --require-wasi) need_wasi=1; shift ;;
        --out) [[ $# -ge 2 && -n $2 && -z $dest ]] || die '--out requires one new path'
               dest=$2; shift 2 ;;
        *) usage >&2; die "unknown option: $1" ;;
    esac
done
[[ -z $dest || ( ! -e $dest && ! -L $dest ) ]] || die 'output already exists'
[[ $(uname -s) == Linux ]] || die 'this check requires a Linux build host'
case "$(uname -m)" in
    x86_64) host=insic-linux-x64 ;;
    aarch64|arm64) host=insic-arm64 ;;
    *) die 'expected a Linux x86-64 or ARM64 host' ;;
esac
root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
seed_dir=$root/compiler/seeds
manifest=$seed_dir/SHA256SUMS
runner=${INSI_WASI_RUNNER:-}
if [[ -n $runner ]]; then
    command -v -- "$runner" >/dev/null || die "WASI runner not found: $runner"
elif command -v wasmedge >/dev/null 2>&1; then
    runner=wasmedge
elif command -v wasmtime >/dev/null 2>&1; then
    runner=wasmtime
elif ((need_wasi)); then
    die 'WASI execution required; set INSI_WASI_RUNNER or install a compatible runner yourself'
fi
work=$(mktemp -d)
out_tmp=''
cleanup() {
    rm -rf -- "$work"
    if [[ -n $out_tmp ]]; then rm -rf -- "$out_tmp"; fi
}
trap cleanup EXIT
mkdir "$work/bundle"
expected_digest() {
    local expected
    expected=$(awk -v file="$1" '$2 == file {print $1}' "$manifest")
    [[ $expected =~ ^[a-f0-9]{64}$ ]] || die "missing or ambiguous checksum: $1"
    printf '%s' "$expected"
}
match_digest() {
    local name=$1 actual expected
    actual=$(sha256sum < "$2"); actual=${actual%% *}
    expected=$(expected_digest "$name")
    [[ $expected == "$actual" ]] || die "checksum mismatch: $name"
}
# No unverified executable is run.
tr 'a-f' 'A-F' < "$seed_dir/$host.hex" | basenc --base16 --decode > "$work/seed"
match_digest "$host" "$work/seed"
chmod 700 "$work/seed"
targets=(insic-linux-x64 insic-arm64 insic.wasm insic.exe libinsi.so insic-macos.o insic-ios.o)
printf 'OK\n' > "$work/expected.stdout"
for target in "${targets[@]}"; do
    "$root/compiler/build-source" "$target" "$work/seed" > "$work/unit"
    # Each compiler below runs on this host and emits its chosen target.
    "$work/seed" < "$work/unit" > "$work/cross"
    chmod 700 "$work/cross"
    "$work/cross" < "$work/unit" > "$work/bundle/$target"
    match_digest "$target" "$work/bundle/$target"
    "$work/cross" < "$work/unit" > "$work/again"
    cmp -- "$work/again" "$work/bundle/$target"
    printf 'REBUILT %s\n' "$target"
    if [[ $target == "$host" ]]; then
        chmod 700 "$work/bundle/$target"
        "$work/bundle/$target" < "$work/unit" > "$work/self"
        cmp -- "$work/self" "$work/bundle/$target"
        "$work/bundle/$target" < "$root/compiler/tests/language.insi" > "$work/native-test"
        chmod 700 "$work/native-test"
        "$work/native-test" < /dev/null > "$work/native.stdout"
        cmp -- "$work/native.stdout" "$work/expected.stdout"
        bash "$root/compiler/tests/test-bool.sh" "$work/bundle/$target"
        bash "$root/compiler/tests/test-enum.sh" "$work/bundle/$target"
        bash "$root/compiler/tests/test-capacity.sh" "$work/bundle/$target"
        bash "$root/compiler/tests/test-struct.sh" "$work/bundle/$target"
        bash "$root/compiler/tests/test-payload.sh" "$work/bundle/$target"
        bash "$root/compiler/tests/test-match.sh" "$work/bundle/$target"
        bash "$root/compiler/tests/test-nested-nominal.sh" "$work/bundle/$target"
        bash "$root/compiler/tests/test-try-result.sh" "$work/bundle/$target"
        bash "$root/compiler/tests/test-scoped-arena.sh" "$work/bundle/$target"
        bash "$root/compiler/tests/test-borrowed-arena.sh" "$work/bundle/$target"
        bash "$root/compiler/tests/test-provenance-arena.sh" "$work/bundle/$target"
        bash "$root/compiler/tests/test-call-provenance.sh" "$work/bundle/$target"
        bash "$root/compiler/tests/test-local-move.sh" "$work/bundle/$target"
        bash "$root/compiler/tests/test-owned-results.sh" "$work/bundle/$target"
        bash "$root/compiler/tests/test-verified-borrow.sh" "$work/bundle/$target"
        bash "$root/compiler/tests/test-websocket.sh" "$work/bundle/$target"
        bash "$root/compiler/tests/test-websocket-handshake.sh" "$work/bundle/$target"
        bash "$root/compiler/tests/test-websocket-upgrade.sh" "$work/bundle/$target"
        bash "$root/compiler/tests/test-lsp-frame.sh" "$work/bundle/$target"
        bash "$root/compiler/tests/test-lsp-position.sh" "$work/bundle/$target"
        if command -v python3 >/dev/null 2>&1; then bash "$root/compiler/tests/test-csv.sh" "$work/bundle/$target"; fi
        if command -v python3 >/dev/null 2>&1; then bash "$root/compiler/tests/test-threshold.sh" "$work/bundle/$target"; fi
        if command -v python3 >/dev/null 2>&1; then bash "$root/compiler/tests/test-stream-stats.sh" "$work/bundle/$target"; fi
        if command -v python3 >/dev/null 2>&1; then bash "$root/compiler/tests/test-ratio.sh" "$work/bundle/$target"; fi
        if command -v python3 >/dev/null 2>&1; then bash "$root/compiler/tests/test-topk.sh" "$work/bundle/$target"; fi
        if command -v python3 >/dev/null 2>&1; then bash "$root/compiler/tests/test-quantile.sh" "$work/bundle/$target"; fi
        if command -v python3 >/dev/null 2>&1; then bash "$root/compiler/tests/test-weighted-quantile.sh" "$work/bundle/$target"; fi
        if command -v python3 >/dev/null 2>&1; then bash "$root/compiler/tests/test-form.sh" "$work/bundle/$target"; fi
        if command -v python3 >/dev/null 2>&1; then bash "$root/tools/dependency-impact/test.sh" "$work/bundle/$target"; fi
        if command -v python3 >/dev/null 2>&1; then bash "$root/examples/web/cart/test.sh" "$work/bundle/$target"; fi
        if command -v python3 >/dev/null 2>&1; then INSI_TEST_WASI_BATCH="${INSI_TEST_WASI_BATCH:-1}" bash "$root/compiler/tests/test-cooperative-timer.sh" "$work/bundle/$target"; fi
        bash "$root/stdlib/package/test.sh" "$work/bundle/$target"
        bash "$root/compiler/tests/test-utc.sh" "$work/bundle/$target"
        bash "$root/compiler/tests/test-cooperative.sh" "$work/bundle/$target"
        bash "$root/compiler/tests/test-cooperative-results.sh" "$work/bundle/$target"
        bash "$root/compiler/tests/test-ordered-set.sh" "$work/bundle/$target"
        if command -v python3 >/dev/null 2>&1; then bash "$root/compiler/tests/test-cooperative-group.sh" "$work/bundle/$target"; fi
        if command -v python3 >/dev/null 2>&1; then bash "$root/compiler/tests/test-cooperative-select.sh" "$work/bundle/$target"; fi
        if command -v python3 >/dev/null 2>&1; then bash "$root/tools/editor/test.sh" "$work/bundle/$target"; fi
        bash "$root/compiler/tools/test-format" "$work/bundle/$target"
        bash "$root/tools/format/test.sh"
        bash "$root/tools/format/test-package.sh"
        if [[ $(uname -m) == x86_64 ]]; then
            bash "$root/compiler/modules/test-package-arm64"
            bash "$root/compiler/modules/test-package-macos-object"
            bash "$root/compiler/modules/test-package-windows-x64"
        fi
        if [[ $(uname -m) == x86_64 ]] && command -v node >/dev/null 2>&1; then
            bash "$root/tools/order-summary/test.sh"
        else
            printf "%s\n" "NOT TESTED HERE: offline order summary native/WASI package suite (Linux x86-64 and Node required)."
        fi
        printf 'RAN %s self-rebuild and native language check\n' "$target"
    elif [[ $target == insic.wasm && -n $runner ]]; then
        "$runner" "$work/bundle/$target" < "$work/unit" > "$work/self.wasm"
        cmp -- "$work/self.wasm" "$work/bundle/$target"
        "$runner" "$work/self.wasm" < "$root/compiler/tests/language.insi" > "$work/test.wasm"
        "$runner" "$work/test.wasm" < /dev/null > "$work/wasi.stdout"
        cmp -- "$work/wasi.stdout" "$work/expected.stdout"
        bash "$root/compiler/tests/test-bool.sh" "$runner" "$work/bundle/$target"
        bash "$root/compiler/tests/test-enum.sh" "$runner" "$work/bundle/$target"
        bash "$root/compiler/tests/test-capacity.sh" "$runner" "$work/bundle/$target"
        bash "$root/compiler/tests/test-struct.sh" "$runner" "$work/bundle/$target"
        bash "$root/compiler/tests/test-payload.sh" "$runner" "$work/bundle/$target"
        bash "$root/compiler/tests/test-match.sh" "$runner" "$work/bundle/$target"
        bash "$root/compiler/tests/test-nested-nominal.sh" "$runner" "$work/bundle/$target"
        bash "$root/compiler/tests/test-try-result.sh" "$runner" "$work/bundle/$target"
        bash "$root/compiler/tests/test-scoped-arena.sh" "$runner" "$work/bundle/$target"
        bash "$root/compiler/tests/test-borrowed-arena.sh" "$runner" "$work/bundle/$target"
        bash "$root/compiler/tests/test-provenance-arena.sh" "$runner" "$work/bundle/$target"
        bash "$root/compiler/tests/test-call-provenance.sh" "$runner" "$work/bundle/$target"
        bash "$root/compiler/tests/test-local-move.sh" "$runner" "$work/bundle/$target"
        bash "$root/compiler/tests/test-owned-results.sh" "$runner" "$work/bundle/$target"
        bash "$root/compiler/tests/test-verified-borrow.sh" "$runner" "$work/bundle/$target"
        if [[ ${INSI_TEST_WASI_BATCH:-1} == 1 ]] && command -v node >/dev/null 2>&1 && command -v python3 >/dev/null 2>&1; then
            python3 "$root/compiler/tests/test-wasi-batch-isolation.py" "$runner" "$work/bundle/$target"
        fi
        INSI_TEST_WASI_BATCH="${INSI_TEST_WASI_BATCH:-1}" bash "$root/compiler/tests/test-websocket.sh" "$runner" "$work/bundle/$target"
        INSI_TEST_WASI_BATCH="${INSI_TEST_WASI_BATCH:-1}" bash "$root/compiler/tests/test-websocket-handshake.sh" "$runner" "$work/bundle/$target"
        INSI_TEST_WASI_BATCH="${INSI_TEST_WASI_BATCH:-1}" bash "$root/compiler/tests/test-websocket-upgrade.sh" "$runner" "$work/bundle/$target"
        bash "$root/compiler/tests/test-lsp-frame.sh" "$runner" "$work/bundle/$target"
        bash "$root/compiler/tests/test-lsp-position.sh" "$runner" "$work/bundle/$target"
        if command -v python3 >/dev/null 2>&1; then bash "$root/compiler/tests/test-csv.sh" "$runner" "$work/bundle/$target"; fi
        if command -v python3 >/dev/null 2>&1; then bash "$root/compiler/tests/test-threshold.sh" "$runner" "$work/bundle/$target"; fi
        if command -v python3 >/dev/null 2>&1; then bash "$root/compiler/tests/test-stream-stats.sh" "$runner" "$work/bundle/$target"; fi
        if command -v python3 >/dev/null 2>&1; then bash "$root/compiler/tests/test-ratio.sh" "$runner" "$work/bundle/$target"; fi
        if command -v python3 >/dev/null 2>&1; then bash "$root/compiler/tests/test-topk.sh" "$runner" "$work/bundle/$target"; fi
        if command -v python3 >/dev/null 2>&1; then bash "$root/compiler/tests/test-quantile.sh" "$runner" "$work/bundle/$target"; fi
        if command -v python3 >/dev/null 2>&1; then bash "$root/compiler/tests/test-weighted-quantile.sh" "$runner" "$work/bundle/$target"; fi
        if command -v python3 >/dev/null 2>&1; then bash "$root/compiler/tests/test-form.sh" "$runner" "$work/bundle/$target"; fi
        if command -v python3 >/dev/null 2>&1; then bash "$root/tools/dependency-impact/test.sh" "$runner" "$work/bundle/$target"; fi
        if command -v python3 >/dev/null 2>&1; then bash "$root/examples/web/cart/test.sh" "$runner" "$work/bundle/$target"; fi
        if command -v python3 >/dev/null 2>&1; then INSI_TEST_WASI_BATCH="${INSI_TEST_WASI_BATCH:-1}" bash "$root/compiler/tests/test-cooperative-timer.sh" "$runner" "$work/bundle/$target"; fi
        bash "$root/stdlib/package/test.sh" "$runner" "$work/bundle/$target"
        INSI_TEST_WASI_BATCH="${INSI_TEST_WASI_BATCH:-1}" bash "$root/compiler/tests/test-utc.sh" "$runner" "$work/bundle/$target"
        INSI_TEST_WASI_BATCH="${INSI_TEST_WASI_BATCH:-1}" bash "$root/compiler/tests/test-cooperative.sh" "$runner" "$work/bundle/$target"
        INSI_TEST_WASI_BATCH="${INSI_TEST_WASI_BATCH:-1}" bash "$root/compiler/tests/test-cooperative-results.sh" "$runner" "$work/bundle/$target"
        bash "$root/compiler/tests/test-ordered-set.sh" "$runner" "$work/bundle/$target"
        if command -v python3 >/dev/null 2>&1; then INSI_TEST_WASI_BATCH="${INSI_TEST_WASI_BATCH:-1}" bash "$root/compiler/tests/test-cooperative-group.sh" "$runner" "$work/bundle/$target"; fi
        if command -v python3 >/dev/null 2>&1; then INSI_TEST_WASI_BATCH="${INSI_TEST_WASI_BATCH:-1}" bash "$root/compiler/tests/test-cooperative-select.sh" "$runner" "$work/bundle/$target"; fi
        if command -v python3 >/dev/null 2>&1; then bash "$root/tools/editor/test.sh" "$runner" "$work/bundle/$target"; fi
        bash "$root/compiler/tools/test-format" "$runner" "$work/bundle/$target"
        if command -v node >/dev/null 2>&1; then
            node "$root/compiler/tests/test-wasm-memory.cjs" "$work/bundle/$target" "$work/seed"
        else
            printf '%s\n' 'SKIP exported WASM memory high-water checks (Node.js unavailable)'
        fi
        printf 'RAN WASI Preview 1 self-rebuild and guest language check\n'
    fi
done
if command -v python3 >/dev/null 2>&1; then
    if [[ -n $runner ]]; then
        if command -v node >/dev/null 2>&1; then
            python3 "$root/compiler/tests/test-differential-expressions.py" --in-process-wasi "$work/bundle/$host" "$runner" "$work/bundle/insic.wasm"
        else
            python3 "$root/compiler/tests/test-differential-expressions.py" "$work/bundle/$host" "$runner" "$work/bundle/insic.wasm"
        fi
    else
        python3 "$root/compiler/tests/test-differential-expressions.py" "$work/bundle/$host"
    fi
else
    printf '%s\n' 'SKIP independent expression oracle (Python 3 unavailable)'
fi
if command -v python3 >/dev/null 2>&1; then
    if [[ -n $runner ]] && command -v node >/dev/null 2>&1; then
        python3 "$root/compiler/tests/test-memory-differential.py" "$work/bundle/$host" "$work/bundle/insic.wasm"
    else
        python3 "$root/compiler/tests/test-memory-differential.py" "$work/bundle/$host"
        printf '%s\n' 'SKIP WASI memory oracle (runner or Node.js unavailable)'
    fi
else
    printf '%s\n' 'SKIP independent memory oracle (Python 3 unavailable)'
fi
if [[ $(uname -m) == x86_64 ]] && command -v python3 >/dev/null 2>&1; then
    if [[ -n $runner ]]; then
        bash "$root/tools/dependencies/test.sh" "$runner"
    else
        bash "$root/tools/dependencies/test.sh"
    fi
fi
if [[ -n $runner ]]; then
    bash "$root/tools/inventory-reconcile/test.sh" "$work/bundle/$host" "$runner" "$work/bundle/insic.wasm"
    bash "$root/tools/catalog-query/test.sh" "$work/bundle/$host" "$runner" "$work/bundle/insic.wasm"
    bash "$root/tools/csv-report/test.sh" "$work/bundle/$host" "$runner" "$work/bundle/insic.wasm"
    bash "$root/tools/keyword-rank/test.sh" "$work/bundle/$host" "$runner" "$work/bundle/insic.wasm"
else
    bash "$root/tools/inventory-reconcile/test.sh" "$work/bundle/$host"
    bash "$root/tools/catalog-query/test.sh" "$work/bundle/$host"
    bash "$root/tools/csv-report/test.sh" "$work/bundle/$host"
    bash "$root/tools/keyword-rank/test.sh" "$work/bundle/$host"
fi
bash "$root/compiler/tests/test-bootstrap-source" "$work/seed"
bash "$root/compiler/device/test-packagers" "$work/seed"
if [[ -z $runner ]]; then printf '%s\n' 'SKIP WASI execution (cross-build verified)' ; fi
printf '%s\n' 'NOT TESTED HERE: other native hosts, Android/iOS device loading, signing, GUI and production readiness.'
(
    cd "$work/bundle"
    sha256sum -- "${targets[@]}" | sort -k2,2 > SHA256SUMS
    sha256sum --check --strict --status SHA256SUMS
)
if [[ -n $dest ]]; then
    parent=$(dirname -- "$dest"); base=$(basename -- "$dest")
    [[ -d $parent && $base != '.' && $base != '..' ]] || die 'expected new directory below existing parent'
    out_tmp=$(mktemp -d -- "$parent/.insi-release.XXXXXXXX")
    cp -- "$work/bundle/"* "$out_tmp/"
    (cd "$out_tmp" && sha256sum --check --strict --status SHA256SUMS)
    mv -Tn -- "$out_tmp" "$dest"
    [[ ! -e $out_tmp ]] || die 'output appeared before final rename; not overwritten'
    out_tmp=''
    printf 'WROTE %s (private local bundle, not published)\n' "$dest"
fi
printf '%s\n' 'PASS: 7 pinned target artifacts; execution coverage is listed separately above.'
