#!/usr/bin/env bash
set -euo pipefail
if (( $# < 1 || $# > 2 )); then echo 'Usage: bash build.sh NEW_DIRECTORY [LOOPBACK_PORT]' >&2; exit 2; fi
exec bash "$(dirname -- "${BASH_SOURCE[0]}")/../build-directory.sh" examples/web/insimen services "${2:-38571}" "$1"
