#!/usr/bin/env bash
# ==============================================================================
# SimonSec - Parrot OS Package Management (APT) Module
# Uses parrot-upgrade when available (Parrot OS recommended rolling upgrade).
# ==============================================================================

[[ -n "${_SIMONSEC_MOD_APT_LOADED:-}" ]] && return 0
readonly _SIMONSEC_MOD_APT_LOADED=1

apt_run_system_upgrade_cli() {
    if has_cmd parrot-upgrade; then
        log_info "Running native Parrot OS upgrade (parrot-upgrade)..."
        run_interruptible run_privileged parrot-upgrade
    else
        log_info "Updating package lists and running full-upgrade..."
        run_interruptible run_privileged apt-get update && \
            run_interruptible run_privileged apt-get full-upgrade
    fi
}

apt_menu_cli() {
    require_cmd apt apt || { cli_pause; return 1; }

    local upgrade_label="System Upgrade (apt full-upgrade)"
    if has_cmd parrot-upgrade; then
        upgrade_label="Parrot System Upgrade (parrot-upgrade)"
    fi

    while true; do
        cli_header "Main Menu > APT Package Manager"
        cli_menu "APT Package Manager" "Back to Main Menu" \
            "$upgrade_label" \
            "Update Package Lists (apt update)" \
            "Install Package(s)" \
            "Remove Package(s)" \
            "Search Packages" \
            "Clean & Autoremove Unused Packages"

        case "$MENU_CHOICE" in
            0) return 0 ;;
            1)
                printf '\n'
                apt_run_system_upgrade_cli
                cli_pause
                ;;
            2)
                printf '\n'
                log_info "Refreshing APT repositories..."
                run_interruptible run_privileged apt update
                cli_pause
                ;;
            3)
                printf '\n'
                local pkgs=""
                if cli_prompt pkgs "Package name(s) separated by space" validate_packages "Enter valid package name(s)."; then
                    local -a pkg_arr=()
                    read -ra pkg_arr <<<"$pkgs"
                    log_info "Installing: ${pkg_arr[*]}"
                    run_interruptible run_privileged apt install "${pkg_arr[@]}"
                    cli_pause
                fi
                ;;
            4)
                printf '\n'
                local pkgs=""
                if cli_prompt pkgs "Package name(s) to remove" validate_packages "Enter valid package name(s)."; then
                    local -a pkg_arr=()
                    read -ra pkg_arr <<<"$pkgs"
                    if cli_confirm "Remove ${pkg_arr[*]}?" "n"; then
                        run_interruptible run_privileged apt remove "${pkg_arr[@]}"
                    fi
                    cli_pause
                fi
                ;;
            5)
                printf '\n'
                local query=""
                if cli_prompt query "Search keyword" validate_non_empty "Enter a search keyword."; then
                    printf '\n'
                    apt search -- "$query" 2>/dev/null || apt-cache search -- "$query"
                    cli_pause
                fi
                ;;
            6)
                printf '\n'
                log_info "Removing unused dependencies and cleaning APT cache..."
                run_interruptible run_privileged apt autoremove && \
                    run_interruptible run_privileged apt autoclean
                cli_pause
                ;;
        esac
    done
}

apt_menu_gui() {
    gui_require_cmd apt apt || return 1

    local upgrade_label="System Upgrade (apt full-upgrade)"
    if has_cmd parrot-upgrade; then
        upgrade_label="Parrot System Upgrade (parrot-upgrade)"
    fi

    local choice
    while true; do
        choice="$(gui_menu "APT Package Manager" "APT Action" \
            "$upgrade_label" \
            "Update Package Lists" \
            "Install Package(s)" \
            "Remove Package(s)" \
            "Search Packages" \
            "Clean & Autoremove")" || return 0

        case "$choice" in
            "$upgrade_label")
                if has_cmd parrot-upgrade; then
                    launch_in_terminal "Parrot System Upgrade" sudo parrot-upgrade
                else
                    launch_in_terminal "System Upgrade" bash -c "sudo apt update && sudo apt full-upgrade"
                fi
                ;;
            "Update Package Lists")
                launch_in_terminal "APT Update" sudo apt update
                ;;
            "Install Package(s)")
                local pkgs=""
                pkgs="$(gui_entry "Install Package(s)" "Enter package name(s) separated by spaces:")" || continue
                if ! validate_packages "$pkgs"; then
                    gui_error "Invalid Input" "Please enter valid package name(s)."
                    continue
                fi
                local -a pkg_arr=()
                read -ra pkg_arr <<<"$pkgs"
                launch_in_terminal "APT Install" sudo apt install "${pkg_arr[@]}"
                ;;
            "Remove Package(s)")
                local pkgs=""
                pkgs="$(gui_entry "Remove Package(s)" "Enter package name(s) to remove:")" || continue
                if ! validate_packages "$pkgs"; then
                    gui_error "Invalid Input" "Please enter valid package name(s)."
                    continue
                fi
                local -a pkg_arr=()
                read -ra pkg_arr <<<"$pkgs"
                if gui_question "Confirm Removal" "Remove package(s): ${pkg_arr[*]}?"; then
                    launch_in_terminal "APT Remove" sudo apt remove "${pkg_arr[@]}"
                fi
                ;;
            "Search Packages")
                local query=""
                query="$(gui_entry "Search Packages" "Enter package name or keyword:")" || continue
                if ! validate_non_empty "$query"; then
                    gui_error "Invalid Input" "Search term cannot be empty."
                    continue
                fi
                apt search -- "$query" 2>&1 | gui_text_info "APT Search: ${query}" 780 520
                ;;
            "Clean & Autoremove")
                launch_in_terminal "APT Cleanup" bash -c "sudo apt autoremove && sudo apt autoclean"
                ;;
        esac
    done
}
