#!/usr/bin/env bash
# ==============================================================================
# SimonSec - Automated Test & Validation Suite
# ==============================================================================
set -euo pipefail

REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
PASS=0
FAIL=0

assert_ok() {
    local desc="$1"
    shift
    if "$@"; then
        printf '[PASS] %s\n' "$desc"
        PASS=$((PASS + 1))
    else
        printf '[FAIL] %s\n' "$desc" >&2
        FAIL=$((FAIL + 1))
    fi
}

assert_fail() {
    local desc="$1"
    shift
    if ! "$@"; then
        printf '[PASS] %s\n' "$desc"
        PASS=$((PASS + 1))
    else
        printf '[FAIL] %s (expected failure)\n' "$desc" >&2
        FAIL=$((FAIL + 1))
    fi
}

# 1. Syntax check all scripts
printf '=== 1. Bash Syntax Checks ===\n'
for script in \
    "${REPO_ROOT}/bin/simonsec" \
    "${REPO_ROOT}/install.sh" \
    "${REPO_ROOT}/simonsec" \
    "${REPO_ROOT}/simonsec_cli.sh" \
    "${REPO_ROOT}/lib/"*.sh \
    "${REPO_ROOT}/modules/"*.sh; do
    assert_ok "bash -n $(basename "$script")" bash -n "$script"
done

# 2. Source common & module libraries and test validators
printf '\n=== 2. Validator Unit Tests ===\n'
SIMONSEC_ROOT="$REPO_ROOT"
# shellcheck source=../lib/common.sh
source "${REPO_ROOT}/lib/common.sh"

assert_ok "validate_non_empty accepts text" validate_non_empty "parrot"
assert_fail "validate_non_empty rejects spaces" validate_non_empty "   "

assert_ok "validate_uint accepts 0" validate_uint "0"
assert_ok "validate_uint accepts 42" validate_uint "42"
assert_fail "validate_uint rejects alpha" validate_uint "abc"
assert_fail "validate_uint rejects negative" validate_uint "-1"

assert_ok "validate_channel accepts 1" validate_channel "1"
assert_ok "validate_channel accepts 36" validate_channel "36"
assert_ok "validate_channel accepts 165" validate_channel "165"
assert_fail "validate_channel rejects 0" validate_channel "0"
assert_fail "validate_channel rejects 200" validate_channel "200"
assert_fail "validate_channel rejects text" validate_channel "ch6"

assert_ok "validate_mac accepts valid MAC" validate_mac "AA:BB:CC:DD:EE:FF"
assert_ok "validate_mac accepts lowercase MAC" validate_mac "01:23:45:67:89:ab"
assert_fail "validate_mac rejects malformed MAC" validate_mac "AA:BB:CC:DD:EE"
assert_fail "validate_mac rejects injection" validate_mac "AA:BB:CC:DD:EE:FF;id"

assert_ok "validate_host_or_ip accepts IPv4" validate_host_or_ip "192.168.1.1"
assert_ok "validate_host_or_ip accepts CIDR" validate_host_or_ip "10.0.0.0/24"
assert_ok "validate_host_or_ip accepts domain" validate_host_or_ip "parrotsec.org"
assert_fail "validate_host_or_ip rejects command injection" validate_host_or_ip "1.1.1.1; rm -rf /"
assert_fail "validate_host_or_ip rejects subshell" validate_host_or_ip '$(whoami)'

assert_ok "validate_port accepts 22" validate_port "22"
assert_ok "validate_port accepts 65535" validate_port "65535"
assert_fail "validate_port rejects 0" validate_port "0"
assert_fail "validate_port rejects 70000" validate_port "70000"

assert_ok "validate_packages accepts multiple pkgs" validate_packages "nmap aircrack-ng mdk4 g++"
assert_fail "validate_packages rejects shell metachars" validate_packages "nmap; whoami"

# 3. CLI flags & non-interactive flows
printf '\n=== 3. CLI Flags & Interactive Menu Smoke Tests ===\n'
assert_ok "bin/simonsec --version" bash -c "\"${REPO_ROOT}/bin/simonsec\" --version | grep -q 'SimonSec 2.0.0'"
assert_ok "bin/simonsec --help" bash -c "\"${REPO_ROOT}/bin/simonsec\" --help | grep -q 'Parrot OS'"
assert_ok "bin/simonsec --check" bash -c "NO_COLOR=1 \"${REPO_ROOT}/bin/simonsec\" --check | grep -q 'SimonSec Dependency Check'"
assert_ok "simonsec_cli.sh --version wrapper" bash -c "\"${REPO_ROOT}/simonsec_cli.sh\" --version | grep -q 'SimonSec 2.0.0'"
assert_fail "bin/simonsec rejects unknown flag" "${REPO_ROOT}/bin/simonsec" --not-a-real-flag >/dev/null 2>&1

# Test menu resilience against invalid input (letters, out-of-range, empty) then clean exit
assert_ok "CLI main menu handles bad inputs and exits cleanly" bash -c "
    out=\$(printf '\nabc\n99\n1\n1\n0\n0\n' | NO_COLOR=1 \"${REPO_ROOT}/bin/simonsec\" 2>&1)
    grep -q 'Invalid choice' <<<\"\$out\" &&
    grep -q 'System Overview' <<<\"\$out\" &&
    grep -q 'Goodbye!' <<<\"\$out\"
"

# Test direct module jump
assert_ok "CLI direct jump 'simonsec diag' works and exits on q" bash -c "
    out=\$(printf 'q\n' | NO_COLOR=1 \"${REPO_ROOT}/bin/simonsec\" diag 2>&1)
    grep -q 'System & Parrot OS Diagnostics' <<<\"\$out\"
"

# 4. End-to-end sandboxed install & uninstall test
printf '\n=== 4. Installer & Uninstaller End-to-End Test ===\n'
TMP_SANDBOX="$(mktemp -d)"
trap 'rm -rf "$TMP_SANDBOX"' EXIT

PREFIX_DIR="${TMP_SANDBOX}/opt/simonsec"
BIN_DIR="${TMP_SANDBOX}/bin"

assert_ok "install.sh installs cleanly in sandbox" \
    "${REPO_ROOT}/install.sh" --local --prefix "$PREFIX_DIR" --bin-dir "$BIN_DIR" --skip-deps --no-desktop --yes >/dev/null

assert_ok "installed simonsec symlink is executable" test -x "${BIN_DIR}/simonsec"
assert_ok "installed simonsec-gui wrapper is executable" test -x "${BIN_DIR}/simonsec-gui"
assert_ok "installed simonsec --version works from outside repo" \
    bash -c "cd /tmp && \"${BIN_DIR}/simonsec\" --version | grep -q 'SimonSec 2.0.0'"
assert_ok "installed simonsec --check works from outside repo" \
    bash -c "cd /tmp && NO_COLOR=1 \"${BIN_DIR}/simonsec\" --check | grep -q 'SimonSec Dependency Check'"

assert_ok "install.sh --uninstall removes all installed files" \
    "${REPO_ROOT}/install.sh" --local --prefix "$PREFIX_DIR" --bin-dir "$BIN_DIR" --no-desktop --yes --uninstall >/dev/null

assert_ok "install dir removed after uninstall" test ! -e "$PREFIX_DIR"
assert_ok "simonsec binary removed after uninstall" test ! -e "${BIN_DIR}/simonsec"
assert_ok "simonsec-gui binary removed after uninstall" test ! -e "${BIN_DIR}/simonsec-gui"

printf '\n=== Summary ===\n'
printf 'Passed: %d  |  Failed: %d\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
