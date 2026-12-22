#!/usr/bin/env bash
# ==============================================================================
# SimonSec - Core Shared Library
# Common constants, styling, OS detection, validation, privilege & tool helpers.
# ==============================================================================

[[ -n "${_SIMONSEC_COMMON_LOADED:-}" ]] && return 0
readonly _SIMONSEC_COMMON_LOADED=1

readonly SIMONSEC_VERSION="2.0.0"
readonly SIMONSEC_NAME="SimonSec"

# ------------------------------------------------------------------------------
# Colors & Formatting (auto-disabled on non-TTY or when NO_COLOR is set)
# ------------------------------------------------------------------------------
init_colors() {
    if [[ -t 1 && -z "${NO_COLOR:-}" && "${TERM:-dumb}" != "dumb" ]]; then
        C_RESET=$'\033[0m'
        C_BOLD=$'\033[1m'
        C_DIM=$'\033[2m'
        C_RED=$'\033[0;31m'
        C_BRED=$'\033[1;31m'
        C_GREEN=$'\033[0;32m'
        C_BGREEN=$'\033[1;32m'
        C_YELLOW=$'\033[0;33m'
        C_BYELLOW=$'\033[1;33m'
        C_BLUE=$'\033[0;34m'
        C_CYAN=$'\033[0;36m'
        C_BCYAN=$'\033[1;36m'
        C_MAGENTA=$'\033[0;35m'
        C_WHITE=$'\033[1;37m'
    else
        C_RESET="" C_BOLD="" C_DIM=""
        C_RED="" C_BRED="" C_GREEN="" C_BGREEN=""
        C_YELLOW="" C_BYELLOW="" C_BLUE=""
        C_CYAN="" C_BCYAN="" C_MAGENTA="" C_WHITE=""
    fi
}
init_colors

# ------------------------------------------------------------------------------
# Logging Helpers
# ------------------------------------------------------------------------------
log_info()    { printf '%b[*]%b %s\n' "${C_BCYAN}" "${C_RESET}" "$*"; }
log_ok()      { printf '%b[+]%b %s\n' "${C_BGREEN}" "${C_RESET}" "$*"; }
log_warn()    { printf '%b[!]%b %s\n' "${C_BYELLOW}" "${C_RESET}" "$*" >&2; }
log_err()     { printf '%b[-]%b %s\n' "${C_BRED}" "${C_RESET}" "$*" >&2; }

# ------------------------------------------------------------------------------
# OS & Parrot OS Detection
# ------------------------------------------------------------------------------
detect_os() {
    OS_ID="unknown"
    OS_NAME="Linux"
    OS_VERSION=""
    IS_PARROT=0

    if [[ -r /etc/os-release ]]; then
        # shellcheck disable=SC1091
        local id="" pretty="" version="" id_like=""
        while IFS='=' read -r k v; do
            v="${v%\"}"
            v="${v#\"}"
            case "$k" in
                ID)          id="$v" ;;
                PRETTY_NAME) pretty="$v" ;;
                VERSION_ID)  version="$v" ;;
                ID_LIKE)     id_like="$v" ;;
            esac
        done < /etc/os-release
        OS_ID="${id:-unknown}"
        OS_NAME="${pretty:-Linux}"
        OS_VERSION="${version:-}"
        if [[ "${OS_ID,,}" == *parrot* || "${OS_NAME,,}" == *parrot* || "${id_like,,}" == *parrot* ]]; then
            IS_PARROT=1
        fi
    fi
}
detect_os

# ------------------------------------------------------------------------------
# Command & Dependency Helpers
# ------------------------------------------------------------------------------
has_cmd() {
    command -v "$1" >/dev/null 2>&1
}

# Check for required commands; prints helpful apt install hint if missing.
# Usage: require_cmd <cmd> [apt_package_name]
require_cmd() {
    local cmd="$1"
    local pkg="${2:-$1}"
    if ! has_cmd "$cmd"; then
        log_err "Required tool '${cmd}' is not installed."
        log_info "Install it on Parrot OS with: ${C_BOLD}sudo apt update && sudo apt install -y ${pkg}${C_RESET}"
        return 1
    fi
    return 0
}

# Detect preferred beacon-flooding tool (Parrot OS ships mdk4; older systems have mdk3)
detect_mdk_tool() {
    if has_cmd mdk4; then
        printf '%s' "mdk4"
    elif has_cmd mdk3; then
        printf '%s' "mdk3"
    else
        return 1
    fi
}

# Check if a graphical display and zenity are available
can_use_gui() {
    [[ -n "${DISPLAY:-}" || -n "${WAYLAND_DISPLAY:-}" ]] && has_cmd zenity
}

# ------------------------------------------------------------------------------
# Privilege Execution Helpers
# ------------------------------------------------------------------------------
is_root() {
    [[ "${EUID:-$(id -u)}" -eq 0 ]]
}

# Run a command with root privileges in CLI mode
run_privileged() {
    if is_root; then
        "$@"
    else
        if ! has_cmd sudo; then
            log_err "'sudo' is not available and you are not running as root."
            return 1
        fi
        sudo "$@"
    fi
}

# Run an interruptible foreground command in CLI so Ctrl+C returns to SimonSec menu
run_interruptible() {
    local rc=0
    trap 'true' INT
    "$@" || rc=$?
    trap - INT
    # 130 is SIGINT — treat interactive stop (Ctrl+C) cleanly
    if [[ "$rc" -eq 130 ]]; then
        printf '\n'
        log_info "Stopped by user (Ctrl+C)."
        return 0
    fi
    return "$rc"
}

# ------------------------------------------------------------------------------
# Parrot OS Terminal Emulator Launcher (for GUI mode interactive tools)
# Prefers Parrot OS's mate-terminal, falls back cleanly to available terminals.
# ------------------------------------------------------------------------------
detect_terminal() {
    local term
    for term in mate-terminal x-terminal-emulator xfce4-terminal konsole gnome-terminal qterminal lxterminal tilix alacritty xterm; do
        if has_cmd "$term"; then
            printf '%s' "$term"
            return 0
        fi
    done
    return 1
}

# Launch a command string inside a new graphical terminal window and pause on exit.
# Usage: launch_in_terminal <window_title> <command_and_args...>
launch_in_terminal() {
    local title="$1"
    shift
    local term
    term="$(detect_terminal)" || {
        log_err "No supported terminal emulator found (install mate-terminal or xterm)."
        return 1
    }

    # Safely quote every argument for bash -c
    local cmd_str="" arg
    for arg in "$@"; do
        cmd_str+="$(printf '%q ' "$arg")"
    done
    local wrapper="${cmd_str}; printf '\n--- Process exited (code %d). Press Enter to close ---' \$?; read -r _"

    case "$term" in
        mate-terminal|gnome-terminal)
            "$term" --title="$title" -- bash -c "$wrapper" &
            ;;
        xfce4-terminal)
            "$term" --title="$title" --command="bash -c $(printf '%q' "$wrapper")" &
            ;;
        konsole)
            "$term" --title "$title" -e bash -c "$wrapper" &
            ;;
        qterminal|lxterminal|xterm|x-terminal-emulator|alacritty|tilix)
            "$term" -e bash -c "$wrapper" &
            ;;
        *)
            "$term" -e bash -c "$wrapper" &
            ;;
    esac
    disown 2>/dev/null || true
}

# ------------------------------------------------------------------------------
# Network & Wireless Discovery Helpers
# ------------------------------------------------------------------------------
# Print wireless interfaces (one per line)
list_wireless_interfaces() {
    local iface found=0

    # Primary: /sys/class/net/*/wireless (fast, zero external deps, accurate on Linux)
    if [[ -d /sys/class/net ]]; then
        for path in /sys/class/net/*; do
            iface="$(basename "$path")"
            if [[ -d "${path}/wireless" || -L "${path}/phy80211" ]]; then
                printf '%s\n' "$iface"
                found=1
            fi
        done
    fi

    # Fallback: iw dev
    if [[ "$found" -eq 0 ]] && has_cmd iw; then
        iw dev 2>/dev/null | awk '$1 == "Interface" { print $2 }'
        found=1
    fi

    # Fallback: iwconfig
    if [[ "$found" -eq 0 ]] && has_cmd iwconfig; then
        iwconfig 2>/dev/null | awk '/^[[:alnum:]_-]+[[:space:]]+IEEE 802\.11/ { print $1 }'
    fi
}

# Print detailed wireless adapter summary (interface, mode, channel)
get_wireless_interface_info() {
    local iface="$1"
    local mode="unknown" chan="-"

    if has_cmd iw; then
        local info
        info="$(iw dev "$iface" info 2>/dev/null || true)"
        mode="$(awk '$1 == "type" { print $2; exit }' <<<"$info")"
        chan="$(awk '$1 == "channel" { print $2; exit }' <<<"$info")"
    elif has_cmd iwconfig; then
        local info
        info="$(iwconfig "$iface" 2>/dev/null || true)"
        mode="$(sed -n 's/.*Mode:\([^ ]*\).*/\1/p' <<<"$info" | head -n1)"
    fi

    printf '%s (mode: %s, ch: %s)' "$iface" "${mode:-unknown}" "${chan:--}"
}

# Print non-loopback network interfaces
list_network_interfaces() {
    if has_cmd ip; then
        ip -o link show 2>/dev/null | awk -F': ' '$2 != "lo" { sub(/@.*/, "", $2); print $2 }'
    elif [[ -d /sys/class/net ]]; then
        for path in /sys/class/net/*; do
            local iface
            iface="$(basename "$path")"
            [[ "$iface" == "lo" ]] && continue
            printf '%s\n' "$iface"
        done
    fi
}

# ------------------------------------------------------------------------------
# Input Validators
# ------------------------------------------------------------------------------
validate_non_empty() {
    [[ -n "${1//[[:space:]]/}" ]]
}

validate_uint() {
    [[ "$1" =~ ^[0-9]+$ ]]
}

validate_channel() {
    [[ "$1" =~ ^[0-9]+$ ]] && (( 10#$1 >= 1 && 10#$1 <= 196 ))
}

validate_mac() {
    [[ "$1" =~ ^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$ ]]
}

validate_host_or_ip() {
    # Allows IPv4, IPv6, CIDR (for nmap), and standard hostnames; blocks shell metacharacters
    [[ -n "$1" && "$1" =~ ^[A-Za-z0-9._:/-]+$ ]]
}

validate_port() {
    [[ "$1" =~ ^[0-9]+$ ]] && (( 10#$1 >= 1 && 10#$1 <= 65535 ))
}

validate_interface() {
    [[ -n "$1" && "$1" =~ ^[A-Za-z0-9_.:-]+$ ]]
}

validate_packages() {
    # Space-separated valid Debian package names
    [[ -n "${1//[[:space:]]/}" && "$1" =~ ^[A-Za-z0-9.+_:[:space:]-]+$ ]]
}

# ------------------------------------------------------------------------------
# Dependency Health Check Report
# ------------------------------------------------------------------------------
check_dependencies_report() {
    local -a tools=(
        "bash:bash:Core shell"
        "ip:iproute2:Network interface management"
        "iw:iw:Modern wireless configuration"
        "curl:curl:HTTP / IP geolocation queries"
        "nmap:nmap:Network & OS scanner"
        "ssh:openssh-client:SSH client"
        "sshpass:sshpass:Non-interactive SSH password auth"
        "airmon-ng:aircrack-ng:WiFi monitor mode"
        "airodump-ng:aircrack-ng:WiFi packet capture & scanner"
        "aireplay-ng:aircrack-ng:WiFi injection & deauth"
        "zenity:zenity:Graphical desktop dialogs (optional)"
        "jq:jq:Pretty JSON formatting (optional)"
    )

    printf '%b=== SimonSec Dependency Check ===%b\n' "${C_BCYAN}" "${C_RESET}"
    printf 'OS Detected : %s' "$OS_NAME"
    if [[ "$IS_PARROT" -eq 1 ]]; then
        printf ' %b(Parrot OS Ready)%b\n' "${C_BGREEN}" "${C_RESET}"
    else
        printf ' %b(Debian/Linux Compatibility Mode)%b\n' "${C_BYELLOW}" "${C_RESET}"
    fi
    printf 'Privilege   : %s\n\n' "$(is_root && echo "root" || echo "user ($(id -un))")"

    local entry cmd pkg desc missing=0
    for entry in "${tools[@]}"; do
        IFS=':' read -r cmd pkg desc <<<"$entry"
        if has_cmd "$cmd"; then
            printf '  %b[OK]%b   %-14s %b(%s)%b\n' "${C_BGREEN}" "${C_RESET}" "$cmd" "${C_DIM}" "$desc" "${C_RESET}"
        else
            printf '  %b[MISS]%b %-14s %b(%s — pkg: %s)%b\n' "${C_BRED}" "${C_RESET}" "$cmd" "${C_DIM}" "$desc" "$pkg" "${C_RESET}"
            missing=$((missing + 1))
        fi
    done

    # Check mdk4 / mdk3
    if has_cmd mdk4; then
        printf '  %b[OK]%b   %-14s %b(Beacon flooding - Parrot OS default)%b\n' "${C_BGREEN}" "${C_RESET}" "mdk4" "${C_DIM}" "${C_RESET}"
    elif has_cmd mdk3; then
        printf '  %b[OK]%b   %-14s %b(Beacon flooding - legacy)%b\n' "${C_BGREEN}" "${C_RESET}" "mdk3" "${C_DIM}" "${C_RESET}"
    else
        printf '  %b[MISS]%b %-14s %b(Beacon flooding — pkg: mdk4)%b\n' "${C_BRED}" "${C_RESET}" "mdk4/mdk3" "${C_DIM}" "${C_RESET}"
        missing=$((missing + 1))
    fi

    # Check Parrot-specific tools (informational)
    printf '\n%bParrot OS Extras:%b\n' "${C_BOLD}" "${C_RESET}"
    if has_cmd parrot-upgrade; then
        printf '  %b[OK]%b   %-14s %b(Parrot rolling system updater)%b\n' "${C_BGREEN}" "${C_RESET}" "parrot-upgrade" "${C_DIM}" "${C_RESET}"
    else
        printf '  %b[INFO]%b %-14s %b(Not installed — will use apt full-upgrade)%b\n' "${C_BYELLOW}" "${C_RESET}" "parrot-upgrade" "${C_DIM}" "${C_RESET}"
    fi
    if has_cmd anonsurf; then
        printf '  %b[OK]%b   %-14s %b(Parrot OS Tor transparent proxy)%b\n' "${C_BGREEN}" "${C_RESET}" "anonsurf" "${C_DIM}" "${C_RESET}"
    else
        printf '  %b[INFO]%b %-14s %b(Optional Parrot OS privacy tool)%b\n' "${C_BYELLOW}" "${C_RESET}" "anonsurf" "${C_DIM}" "${C_RESET}"
    fi
    local term=""
    if term="$(detect_terminal 2>/dev/null)"; then
        printf '  %b[OK]%b   %-14s %b(GUI terminal backend)%b\n' "${C_BGREEN}" "${C_RESET}" "$term" "${C_DIM}" "${C_RESET}"
    else
        printf '  %b[INFO]%b %-14s %b(No graphical terminal emulator detected)%b\n' "${C_BYELLOW}" "${C_RESET}" "terminal" "${C_DIM}" "${C_RESET}"
    fi

    printf '\n'
    if [[ "$missing" -eq 0 ]]; then
        log_ok "All core dependencies are installed!"
    else
        log_warn "${missing} tool(s) missing. Run ${C_BOLD}./install.sh${C_RESET} to install dependencies automatically."
    fi
}
