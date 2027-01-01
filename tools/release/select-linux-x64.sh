#!/usr/bin/env bash
# Select an installed portable candidate in a dedicated private workspace.
set -euo pipefail
export LC_ALL=C
umask 077

contract=linux-x86_64-portable-v30
compiler=cc6a38ec7cc170d8c412632c21b59aef61f1063174e34a4da56f063932ae7c6c
die() { printf 'InsiLang selection: %s\n' "$*" >&2; exit 2; }
usage() {
    printf '%s\n' \
      'Usage: bash tools/release/select-linux-x64.sh init --state NEW_DIR --prefix INSTALL --manifest-sha256 PIN' \
      '       bash tools/release/select-linux-x64.sh activate --state STATE --prefix INSTALL --manifest-sha256 PIN' \
      '       bash tools/release/select-linux-x64.sh rollback --state STATE' \
      '       bash tools/release/select-linux-x64.sh current --state STATE'
}
action=${1:-}
case $action in
    --help|-h) usage; exit 0 ;;
    init|activate|rollback|current) shift ;;
    *) usage >&2; die 'choose a selection action' ;;
esac
state='' prefix='' pin=''
while (($#)); do
    case $1 in
        --state) [[ $# -ge 2 && -n $2 && -z $state ]] || die '--state needs one directory'
                 state=$2; shift 2 ;;
        --prefix) [[ $# -ge 2 && -n $2 && -z $prefix ]] || die '--prefix needs one installation'
                  prefix=$2; shift 2 ;;
        --manifest-sha256) [[ $# -ge 2 && -n $2 && -z $pin ]] || die '--manifest-sha256 needs one pinned digest'
                           pin=$2; shift 2 ;;
        *) die "unknown option: $1" ;;
    esac
done
valid_hash() { [[ $1 =~ ^[a-f0-9]{64}$ ]]; }
valid_path() { [[ $1 != *$'\n'* && $1 != *$'\r'* ]]; }
[[ -n $state ]] && valid_path "$state" || die 'supply a state path without a line break'
if [[ $action == init || $action == activate ]]; then
    [[ -n $prefix ]] && valid_path "$prefix" && valid_hash "$pin" || die 'supply an install path and its trusted manifest SHA-256'
else
    [[ -z $prefix && -z $pin ]] || die 'this action takes only --state'
fi
for tool in uname dirname basename realpath mktemp mkdir rmdir mv rm cmp sha256sum stat; do
    command -v -- "$tool" >/dev/null || die "required command not found: $tool"
done
[[ $(uname -s)-$(uname -m) == Linux-x86_64 ]] || die 'only Linux x86-64 is covered'

physical_dir() {
    local p
    [[ -d $1 && ! -L $1 ]] || die "expected a real existing directory: $1"
    IFS= read -r -d '' p < <(realpath -e -z -- "$1") || die 'cannot resolve directory'
    valid_path "$p" || die 'resolved path contains a line break'
    printf '%s' "$p"
}
if [[ $action == init ]]; then
    [[ $state != */ ]] || die 'omit the trailing slash from new --state'
    parent=$(physical_dir "$(dirname -- "$state")")
    leaf=$(basename -- "$state")
    [[ $leaf != . && $leaf != .. && $leaf != / ]] || die 'expected a new state directory'
    state=${parent%/}/$leaf
    [[ ! -e $state && ! -L $state ]] || die 'state already exists; not overwritten'
else
    state=$(physical_dir "$state")
fi

work='' lock='' staged='' new_state=''
cleanup() {
    if [[ -n $staged ]]; then rm -f -- "$staged"; fi
    if [[ -n $new_state ]]; then
        rm -f -- "$new_state/selection"
        rmdir -- "$new_state"
    fi
    if [[ -n $lock ]]; then rmdir -- "$lock"; fi
    if [[ -n $work ]]; then rm -rf -- "$work"; fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

bounded_file() {
    local size
    size=$(stat -c %s -- "$1") || die 'cannot determine file size'
    [[ $size =~ ^[0-9]+$ && $size -le $2 ]] || die "file exceeds the selection contract: $1"
}
load_state() {
    local -a fields=()
    [[ -f $state/selection && ! -L $state/selection ]] || die 'no regular selection record in this state directory'
    bounded_file "$state/selection" 16384
    mapfile -t fields < "$state/selection"
    [[ ${#fields[@]} == 5 && ${fields[0]} == insi-selection-v1 &&
       ${fields[1]} == current=/* && ${fields[2]} == current-manifest-sha256=* &&
       ${fields[3]} == previous=* && ${fields[4]} == previous-manifest-sha256=* ]] || die 'invalid selection record'
    active=${fields[1]#current=}
    active_pin=${fields[2]#current-manifest-sha256=}
    prior=${fields[3]#previous=}
    prior_pin=${fields[4]#previous-manifest-sha256=}
    valid_path "$active" && valid_path "$prior" && valid_hash "$active_pin" || die 'invalid selection record paths or digests'
    if [[ -n $prior || -n $prior_pin ]]; then
        [[ $prior == /* && $prior != "$active" ]] && valid_hash "$prior_pin" || die 'invalid previous selection'
    fi
}
enforce_separate() {
    if [[ $1 == / || $state == / || $1 == "$state" ||
          $1 == "$state/"* || $state == "$1/"* ]]; then
        die 'selection state and installation directories must be separate'
    fi
}
write_state() {
    printf 'insi-selection-v1\ncurrent=%s\ncurrent-manifest-sha256=%s\nprevious=%s\nprevious-manifest-sha256=%s\n' \
        "$1" "$2" "$3" "$4"
}
# The expected digest comes from the operator's trusted install record.
# Validate the exact path list before allowing sha256sum to read any entries.
verify_install() {
    local i p=$1 expected=$2 label=$3 got line prefix_digest
    local -a manifest=() receipt=()
    local -a names=(RELEASE bin/insi-build bin/insic share/insilang/hello.insi share/insilang/io.insi)
    enforce_separate "$p"
    [[ $(physical_dir "$p") == "$p" ]] || die "install path is not the stored directory: $p"
    for i in bin share share/insilang; do
        [[ -d $p/$i && ! -L $p/$i ]] || die "not a regular installation directory: $i"
    done
    for i in SHA256SUMS "${names[@]}"; do
        [[ -f $p/$i && ! -L $p/$i ]] || die "not a regular package file: $i"
    done
    bounded_file "$p/SHA256SUMS" 1024
    bounded_file "$p/RELEASE" 512
    bounded_file "$p/bin/insi-build" 16384
    bounded_file "$p/bin/insic" 64160
    bounded_file "$p/share/insilang/hello.insi" 65536
    bounded_file "$p/share/insilang/io.insi" 65536
    got=$(sha256sum < "$p/SHA256SUMS")
    [[ ${got%% *} == "$expected" ]] || die 'installed manifest does not match the pinned digest'
    mapfile -t manifest < "$p/SHA256SUMS"
    [[ ${#manifest[@]} == ${#names[@]} ]] || die 'unexpected installed manifest records'
    for i in "${!names[@]}"; do
        line=${manifest[i]}
        prefix_digest=${line:0:64}
        valid_hash "$prefix_digest" && [[ $line == "$prefix_digest  ${names[i]}" ]] || die 'unexpected installed manifest path'
    done
    [[ ${manifest[2]} == "$compiler  bin/insic" ]] || die 'different portable compiler contract'
    (cd -- "$p" && sha256sum --check --strict --status SHA256SUMS) || die 'installed package checksum mismatch'
    mapfile -t receipt < "$p/RELEASE"
    [[ ${#receipt[@]} == 6 && ${receipt[0]} == format=1 && ${receipt[1]} == "contract=$contract" &&
       ${receipt[2]} =~ ^source-commit=[a-f0-9]{40}$ && ${receipt[3]} == host=linux-x86_64 &&
       ${receipt[4]} == profile=portable && ${receipt[5]} == "compiler-sha256=$compiler" ]] || die 'unsupported install receipt'
    [[ -x $p/bin/insi-build && -x $p/bin/insic ]] || die 'installed executables are not runnable'
    "$p/bin/insi-build" --version > "$work/$label.version" || die 'installed build command did not report a version'
    printf 'InsiLang %s\n' "$contract" | cmp -s - "$work/$label.version" || die 'installed build command reported a different contract'
    "$p/bin/insi-build" --out "$work/$label" "$p/share/insilang/hello.insi" || die 'installed smoke program did not build'
    "$work/$label" < /dev/null > "$work/$label.out" || die 'installed smoke program failed to run'
    printf 'Hello, InsiLang!\n' | cmp -s - "$work/$label.out" || die 'installed smoke output differs'
}
if [[ $action == current ]]; then
    load_state
    printf '%s\n' "$active"
    exit 0
fi

work=$(mktemp -d) || die 'cannot create a private smoke directory'
if [[ $action == init || $action == activate ]]; then prefix=$(physical_dir "$prefix"); fi
if [[ $action == init ]]; then
    verify_install "$prefix" "$pin" first
    new_state=$(mktemp -d -- "$parent/.insi-state.XXXXXXXX") || die 'cannot stage new selection state'
    write_state "$prefix" "$pin" '' '' > "$new_state/selection"
    mv -Tn -- "$new_state" "$state" || die 'cannot place selection state'
    [[ ! -e $new_state ]] || die 'state appeared during initialization; not overwritten'
    new_state=''
else
    mkdir -- "$state/.change-lock" 2>/dev/null || die 'selection state is already locked'
    lock=$state/.change-lock
    load_state
    if [[ $action == activate ]]; then
        [[ $prefix != "$active" ]] || die 'installation is already selected'
        verify_install "$active" "$active_pin" retained
        verify_install "$prefix" "$pin" candidate
        next=$prefix next_pin=$pin
        keep=$active keep_pin=$active_pin
    else
        [[ -n $prior ]] || die 'there is no prior selection to roll back to'
        verify_install "$prior" "$prior_pin" rollback
        # A failed current prefix is not automatically a valid fallback.
        next=$prior next_pin=$prior_pin
        keep='' keep_pin=''
    fi
    staged=$(mktemp -- "$state/.selection.XXXXXXXX") || die 'cannot stage selection record'
    write_state "$next" "$next_pin" "$keep" "$keep_pin" > "$staged"
    mv -Tf -- "$staged" "$state/selection" || die 'cannot switch selection record'
    staged=''
    prefix=$next
fi
printf 'Selected %s\n' "$prefix"
