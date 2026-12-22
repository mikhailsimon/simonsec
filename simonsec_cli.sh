#!/usr/bin/env bash
# Backwards-compatible wrapper for SimonSec CLI
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
exec "${SCRIPT_DIR}/bin/simonsec" "$@"
