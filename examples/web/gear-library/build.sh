#!/usr/bin/env bash
set -euo pipefail
if [[ ${1-} == --verify ]]; then
    [[ $# -eq 3 ]] || exit 2
    exec bash "$(dirname -- "${BASH_SOURCE[0]}")/../build-directory.sh" --verify-http gear-library "$2" "$3" 424
fi
if (( $# < 1 || $# > 2 )); then echo 'Usage: bash build.sh NEW_DIRECTORY [LOOPBACK_PORT]' >&2; exit 2; fi
exec bash "$(dirname -- "${BASH_SOURCE[0]}")/../build-directory.sh" examples/web/gear-library gear "${2:-38572}" "$1" pairquery
