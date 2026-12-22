#!/usr/bin/env bash
# ==============================================================================
# SimonSec - Terminal Installer & Uninstaller for Parrot OS (and Debian/Kali)
# ==============================================================================
set -euo pipefail

SOURCE_DIR="$(cd -- "$(dirname -- "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
# shellcheck source=lib/common.sh
source "${SOURCE_DIR}/lib/common.sh"

# Defaults
INSTALL_MODE="system"      # system (/opt/simonsec) or local (~/.local/share/simonsec)
INSTALL_DIR=""
BIN_DIR=""
DESKTOP_DIR=""
ASSUME_YES=0
SKIP_DEPS=0
INSTALL_DESKTOP=1
ACTION="install"

print_installer_help() {
    cat <<EOF
${SIMONSEC_NAME} v${SIMONSEC_VERSION} - Parrot OS Terminal Installer

Usage:
  ./install.sh [OPTIONS]

Options:
  -y, --yes            Non-interactive mode (accept defaults automatically)
      --local          Install for current user only (~/.local/share/simonsec & ~/.local/bin)
      --prefix DIR     Custom installation directory
      --bin-dir DIR    Custom executable directory for 'simonsec' command
      --skip-deps      Skip APT dependency check & installation
      --no-desktop     Do not install the Parrot OS Applications menu (.desktop) entry
      --uninstall      Uninstall SimonSec (combine with --local if installed locally)
  -h, --help           Show this help message

Examples:
  sudo ./install.sh                  # Interactive system-wide install on Parrot OS
  ./install.sh --local --skip-deps   # User-local install without sudo
  sudo ./install.sh --yes            # Unattended full Parrot OS install
  sudo ./install.sh --uninstall      # Remove system-wide installation
EOF
}

parse_args() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            -y|--yes)
                ASSUME_YES=1
                shift
                ;;
            --local)
                INSTALL_MODE="local"
                shift
                ;;
            --prefix)
                [[ $# -lt 2 ]] && { log_err "--prefix requires a directory argument."; exit 2; }
                INSTALL_DIR="$2"
                shift 2
                ;;
            --bin-dir)
                [[ $# -lt 2 ]] && { log_err "--bin-dir requires a directory argument."; exit 2; }
                BIN_DIR="$2"
                shift 2
                ;;
            --skip-deps)
                SKIP_DEPS=1
                shift
                ;;
            --no-desktop)
                INSTALL_DESKTOP=0
                shift
                ;;
            --uninstall)
                ACTION="uninstall"
                shift
                ;;
            -h|--help)
                print_installer_help
                exit 0
                ;;
            *)
                log_err "Unknown option: $1"
                printf 'Run "./install.sh --help" for usage.\n' >&2
                exit 2
                ;;
        esac
    done

    if [[ "$INSTALL_MODE" == "local" ]]; then
        INSTALL_DIR="${INSTALL_DIR:-${HOME}/.local/share/simonsec}"
        BIN_DIR="${BIN_DIR:-${HOME}/.local/bin}"
        DESKTOP_DIR="${HOME}/.local/share/applications"
    else
        INSTALL_DIR="${INSTALL_DIR:-/opt/simonsec}"
        BIN_DIR="${BIN_DIR:-/usr/local/bin}"
        DESKTOP_DIR="/usr/share/applications"
    fi
}

print_installer_banner() {
    printf '\n'
    if [[ -r "${SOURCE_DIR}/assets/banner.txt" ]]; then
        printf '%b' "${C_BCYAN}"
        cat "${SOURCE_DIR}/assets/banner.txt"
        printf '%b\n' "${C_RESET}"
    fi
    printf '  %b%s v%s — Parrot OS Terminal Installer%b\n' \
        "${C_BOLD}${C_WHITE}" "$SIMONSEC_NAME" "$SIMONSEC_VERSION" "${C_RESET}"
    printf '  %b────────────────────────────────────────────────────────%b\n' "${C_DIM}" "${C_RESET}"
    if [[ "$IS_PARROT" -eq 1 ]]; then
        log_ok "Detected ${OS_NAME} (Native Parrot OS support enabled)"
    else
        log_warn "Detected ${OS_NAME} (Designed for Parrot OS; running in Debian/Linux compatibility mode)"
    fi
    printf '\n'
}

confirm_step() {
    local prompt="$1"
    local default="${2:-y}"
    if [[ "$ASSUME_YES" -eq 1 || ! -t 0 ]]; then
        return 0
    fi
    local hint="[Y/n]"
    [[ "${default,,}" == "n" ]] && hint="[y/N]"
    local ans=""
    read -rp "  ${C_BYELLOW}${prompt}${C_RESET} ${hint}: " ans || return 1
    ans="${ans:-$default}"
    [[ "${ans,,}" == "y" || "${ans,,}" == "yes" ]]
}

# Execute a filesystem command with sudo if installing system-wide and not root
fs_exec() {
    if [[ "$INSTALL_MODE" == "local" ]] || is_root; then
        "$@"
    else
        sudo "$@"
    fi
}

install_dependencies() {
    if [[ "$SKIP_DEPS" -eq 1 ]]; then
        log_info "Skipping dependency installation (--skip-deps)."
        return 0
    fi

    if ! has_cmd apt-get; then
        log_warn "'apt-get' not found. Skipping automatic dependency installation."
        return 0
    fi

    # Map command -> Debian/Parrot package
    local -a checks=(
        "ip:iproute2"
        "iw:iw"
        "curl:curl"
        "nmap:nmap"
        "ssh:openssh-client"
        "sshpass:sshpass"
        "airmon-ng:aircrack-ng"
        "lspci:pciutils"
        "jq:jq"
        "zenity:zenity"
    )

    local -a missing_pkgs=()
    local entry cmd pkg
    for entry in "${checks[@]}"; do
        IFS=':' read -r cmd pkg <<<"$entry"
        if ! has_cmd "$cmd"; then
            missing_pkgs+=("$pkg")
        fi
    done

    # Check mdk4 (Parrot OS default) or mdk3
    if ! has_cmd mdk4 && ! has_cmd mdk3; then
        if apt-cache show mdk4 >/dev/null 2>&1; then
            missing_pkgs+=("mdk4")
        elif apt-cache show mdk3 >/dev/null 2>&1; then
            missing_pkgs+=("mdk3")
        else
            missing_pkgs+=("mdk4")
        fi
    fi

    if [[ "${#missing_pkgs[@]}" -eq 0 ]]; then
        log_ok "All Parrot OS dependencies are already installed."
        return 0
    fi

    log_info "Missing packages detected: ${C_BOLD}${missing_pkgs[*]}${C_RESET}"
    if ! confirm_step "Install missing packages via APT now?" "y"; then
        log_warn "Skipped dependency installation. Some modules may prompt to install missing tools."
        return 0
    fi

    log_info "Updating APT package index..."
    run_privileged apt-get update -qq

    local -a installed=() failed=()
    for pkg in "${missing_pkgs[@]}"; do
        if run_privileged apt-get install -y -qq "$pkg" >/dev/null 2>&1; then
            installed+=("$pkg")
            log_ok "Installed ${pkg}"
        else
            failed+=("$pkg")
            log_warn "Could not install optional/extra package '${pkg}' (continuing)."
        fi
    done

    if [[ "${#failed[@]}" -gt 0 ]]; then
        log_warn "Some packages were unavailable in current repos: ${failed[*]}"
    fi
}

do_install() {
    print_installer_banner

    printf '  %bInstall Plan:%b\n' "${C_BOLD}" "${C_RESET}"
    printf '    Mode          : %s\n' "$INSTALL_MODE"
    printf '    Install Dir   : %s\n' "$INSTALL_DIR"
    printf '    Binary Dir    : %s\n' "$BIN_DIR"
    printf '    Desktop Entry : %s\n\n' "$( [[ "$INSTALL_DESKTOP" -eq 1 ]] && echo "${DESKTOP_DIR}/simonsec.desktop" || echo "Disabled" )"

    if [[ "$INSTALL_MODE" == "system" ]] && ! is_root; then
        if ! has_cmd sudo; then
            log_err "System-wide installation requires root or sudo. Use --local for user-only install."
            exit 1
        fi
        log_info "System-wide installation will request sudo privileges."
    fi

    if ! confirm_step "Proceed with SimonSec installation?" "y"; then
        log_info "Installation cancelled."
        exit 0
    fi

    printf '\n'
    install_dependencies

    log_info "Copying SimonSec files to ${INSTALL_DIR}..."
    fs_exec mkdir -p "${INSTALL_DIR}" "${BIN_DIR}"
    fs_exec rm -rf "${INSTALL_DIR}/bin" "${INSTALL_DIR}/lib" "${INSTALL_DIR}/modules" "${INSTALL_DIR}/assets"
    fs_exec cp -r "${SOURCE_DIR}/bin" "${SOURCE_DIR}/lib" "${SOURCE_DIR}/modules" "${SOURCE_DIR}/assets" "${INSTALL_DIR}/"
    fs_exec cp "${SOURCE_DIR}/README.md" "${INSTALL_DIR}/README.md"

    log_info "Setting executable permissions..."
    fs_exec chmod 0755 "${INSTALL_DIR}/bin/simonsec"
    fs_exec chmod 0644 "${INSTALL_DIR}/lib/"*.sh "${INSTALL_DIR}/modules/"*.sh "${INSTALL_DIR}/assets/"*

    log_info "Linking executables in ${BIN_DIR}..."
    fs_exec ln -sfn "${INSTALL_DIR}/bin/simonsec" "${BIN_DIR}/simonsec"

    # Convenience wrapper for launching GUI directly from terminal or desktop
    local tmp_gui
    tmp_gui="$(mktemp)"
    cat >"$tmp_gui" <<EOF
#!/usr/bin/env bash
exec "${BIN_DIR}/simonsec" --gui "\$@"
EOF
    fs_exec install -m 0755 "$tmp_gui" "${BIN_DIR}/simonsec-gui"
    rm -f "$tmp_gui"

    if [[ "$INSTALL_DESKTOP" -eq 1 && -r "${SOURCE_DIR}/assets/simonsec.desktop" ]]; then
        log_info "Installing Parrot OS desktop entry..."
        fs_exec mkdir -p "$DESKTOP_DIR"
        local tmp_desktop
        tmp_desktop="$(mktemp)"
        sed "s|SIMONSEC_BIN|${BIN_DIR}/simonsec|g" "${SOURCE_DIR}/assets/simonsec.desktop" >"$tmp_desktop"
        fs_exec install -m 0644 "$tmp_desktop" "${DESKTOP_DIR}/simonsec.desktop"
        rm -f "$tmp_desktop"
        if has_cmd update-desktop-database; then
            fs_exec update-desktop-database "$DESKTOP_DIR" 2>/dev/null || true
        fi
    fi

    printf '\n'
    log_ok "${SIMONSEC_NAME} v${SIMONSEC_VERSION} installed successfully!"
    printf '\n'

    # Warn if BIN_DIR is not on PATH (common for ~/.local/bin)
    case ":${PATH}:" in
        *":${BIN_DIR}:"*) ;;
        *)
            log_warn "${BIN_DIR} is not currently in your PATH."
            printf '  Add this line to ~/.bashrc or ~/.zshrc:\n'
            printf '    %bexport PATH="%s:$PATH"%b\n\n' "${C_BOLD}" "$BIN_DIR" "${C_RESET}"
            ;;
    esac

    printf '  %bQuick Start:%b\n' "${C_BOLD}${C_WHITE}" "${C_RESET}"
    printf '    %bsimonsec%b           Launch interactive CLI menu\n' "${C_BCYAN}" "${C_RESET}"
    printf '    %bsimonsec --gui%b     Launch Zenity desktop GUI (or %bsimonsec-gui%b)\n' "${C_BCYAN}" "${C_RESET}" "${C_BCYAN}" "${C_RESET}"
    printf '    %bsimonsec wifi%b      Jump directly to Wireless Toolkit\n' "${C_BCYAN}" "${C_RESET}"
    printf '    %bsimonsec --check%b   Verify Parrot OS dependencies\n' "${C_BCYAN}" "${C_RESET}"
    printf '    %bsimonsec --help%b    Show all options\n\n' "${C_BCYAN}" "${C_RESET}"
}

do_uninstall() {
    print_installer_banner
    log_info "Target uninstall paths:"
    printf '    Install Dir   : %s\n' "$INSTALL_DIR"
    printf '    Binaries      : %s/simonsec, %s/simonsec-gui\n' "$BIN_DIR" "$BIN_DIR"
    printf '    Desktop Entry : %s/simonsec.desktop\n\n' "$DESKTOP_DIR"

    if ! confirm_step "Remove SimonSec from these locations?" "n"; then
        log_info "Uninstall cancelled."
        exit 0
    fi

    fs_exec rm -f "${BIN_DIR}/simonsec" "${BIN_DIR}/simonsec-gui"
    fs_exec rm -f "${DESKTOP_DIR}/simonsec.desktop"
    fs_exec rm -rf "${INSTALL_DIR}"

    if has_cmd update-desktop-database && [[ -d "$DESKTOP_DIR" ]]; then
        fs_exec update-desktop-database "$DESKTOP_DIR" 2>/dev/null || true
    fi

    log_ok "${SIMONSEC_NAME} has been uninstalled."
}

main() {
    parse_args "$@"
    if [[ "$ACTION" == "uninstall" ]]; then
        do_uninstall
    else
        do_install
    fi
}

main "$@"
