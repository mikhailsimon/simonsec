#!/usr/bin/env bash
# ==============================================================================
# SimonSec - Interactive CLI UI Framework
# Clean menus, banners, validated prompts, and interface pickers for terminals.
# ==============================================================================

[[ -n "${_SIMONSEC_UI_CLI_LOADED:-}" ]] && return 0
readonly _SIMONSEC_UI_CLI_LOADED=1

# Print the SimonSec header with Parrot OS status bar and breadcrumb
# Usage: cli_header "Main Menu > Wireless Toolkit"
cli_header() {
    local breadcrumb="${1:-Main Menu}"
    local banner_file="${SIMONSEC_ROOT}/assets/banner.txt"

    if [[ -t 1 ]]; then
        clear 2>/dev/null || printf '\033[2J\033[H'
    fi

    if [[ -r "$banner_file" ]]; then
        printf '%b' "${C_BCYAN}"
        cat "$banner_file"
        printf '%b\n' "${C_RESET}"
    else
        printf '%b=== %s ===%b\n\n' "${C_BCYAN}" "$SIMONSEC_NAME" "${C_RESET}"
    fi

    local os_badge
    if [[ "$IS_PARROT" -eq 1 ]]; then
        os_badge="${C_BGREEN}${OS_NAME}${C_RESET}"
    else
        os_badge="${C_BYELLOW}${OS_NAME}${C_RESET}"
    fi

    local priv_badge
    if is_root; then
        priv_badge="${C_BRED}root${C_RESET}"
    else
        priv_badge="${C_DIM}$(id -un)${C_RESET}"
    fi

    printf '  %b%s v%s%b  |  %b  |  %b\n' \
        "${C_BOLD}${C_WHITE}" "$SIMONSEC_NAME" "$SIMONSEC_VERSION" "${C_RESET}" \
        "$os_badge" "$priv_badge"
    printf '  %b%s%b\n' "${C_DIM}" "────────────────────────────────────────────────────────" "${C_RESET}"
    printf '  %bLocation:%b %b%s%b\n\n' "${C_DIM}" "${C_RESET}" "${C_CYAN}" "$breadcrumb" "${C_RESET}"
}

# Pause until the user presses Enter
cli_pause() {
    local msg="${1:-Press Enter to continue...}"
    printf '\n'
    if [[ -t 0 ]]; then
        read -rp "${C_DIM}${msg}${C_RESET}" _ || true
    fi
}

# Render a numbered menu and validate selection iteratively (no recursion).
# Sets global variable MENU_CHOICE (0..N). Returns 0 on valid pick, 1 on EOF.
# Usage: cli_menu "Section Title" "Back to Main Menu" "Option 1" "Option 2" ...
cli_menu() {
    local title="$1"
    local zero_label="$2"
    shift 2
    local -a items=("$@")
    local count="${#items[@]}"
    local i choice

    printf '  %b%s%b\n' "${C_BOLD}${C_WHITE}" "$title" "${C_RESET}"
    for (( i = 0; i < count; i++ )); do
        printf '   %b[%d]%b %s\n' "${C_BCYAN}" $((i + 1)) "${C_RESET}" "${items[$i]}"
    done
    printf '   %b[0]%b %b%s%b\n\n' "${C_BYELLOW}" "${C_RESET}" "${C_DIM}" "$zero_label" "${C_RESET}"

    while true; do
        if ! read -rp "  ${C_BGREEN}simonsec>${C_RESET} " choice; then
            MENU_CHOICE=0
            return 1
        fi
        # Trim whitespace
        choice="${choice#"${choice%%[![:space:]]*}"}"
        choice="${choice%"${choice##*[![:space:]]}"}"

        if [[ "${choice,,}" == "q" || "${choice,,}" == "quit" || "${choice,,}" == "exit" || "${choice,,}" == "b" || "${choice,,}" == "back" ]]; then
            MENU_CHOICE=0
            return 0
        fi

        if [[ "$choice" =~ ^[0-9]+$ ]] && (( 10#$choice >= 0 && 10#$choice <= count )); then
            MENU_CHOICE=$((10#$choice))
            return 0
        fi

        log_warn "Invalid choice. Enter a number from 0 to ${count} (or 'q' to go back)."
    done
}

# Validated input prompt. Enter 'q' to cancel (returns 1).
# Usage: cli_prompt <out_var> <prompt_label> [validator_fn] [error_msg] [default_val]
cli_prompt() {
    local __out_var="$1"
    local label="$2"
    local validator="${3:-validate_non_empty}"
    local err_msg="${4:-Input cannot be empty.}"
    local default_val="${5:-}"
    local input="" display_prompt=""

    if [[ -n "$default_val" ]]; then
        display_prompt="  ${C_CYAN}${label}${C_RESET} ${C_DIM}[${default_val}]${C_RESET}: "
    else
        display_prompt="  ${C_CYAN}${label}${C_RESET} ${C_DIM}(or 'q' to cancel)${C_RESET}: "
    fi

    while true; do
        if ! read -rp "$display_prompt" input; then
            return 1
        fi
        if [[ -z "$input" && -n "$default_val" ]]; then
            input="$default_val"
        fi
        if [[ "${input,,}" == "q" ]]; then
            log_info "Cancelled."
            return 1
        fi
        if "$validator" "$input"; then
            printf -v "$__out_var" '%s' "$input"
            return 0
        fi
        log_warn "$err_msg"
    done
}

# Hidden password prompt (returns 1 on EOF)
# Usage: cli_prompt_password <out_var> <prompt_label>
cli_prompt_password() {
    local __out_var="$1"
    local label="$2"
    local secret=""

    printf '  %b%s%b: ' "${C_CYAN}" "$label" "${C_RESET}"
    if ! read -rs secret; then
        printf '\n'
        return 1
    fi
    printf '\n'
    printf -v "$__out_var" '%s' "$secret"
    return 0
}

# Yes/No confirmation prompt. Returns 0 for yes, 1 for no.
# Usage: cli_confirm "Proceed?" "y"
cli_confirm() {
    local label="$1"
    local default="${2:-n}"
    local hint="[y/N]"
    [[ "${default,,}" == "y" ]] && hint="[Y/n]"

    local ans=""
    if ! read -rp "  ${C_BYELLOW}${label}${C_RESET} ${hint}: " ans; then
        return 1
    fi
    ans="${ans:-$default}"
    [[ "${ans,,}" == "y" || "${ans,,}" == "yes" ]]
}

# Interactive wireless interface picker with auto-detection & manual fallback.
# Usage: cli_pick_wireless_iface <out_var>
cli_pick_wireless_iface() {
    local __out_var="$1"
    local -a ifaces=()
    local line
    while IFS= read -r line; do
        [[ -n "$line" ]] && ifaces+=("$line")
    done < <(list_wireless_interfaces)

    printf '\n'
    if [[ "${#ifaces[@]}" -eq 0 ]]; then
        log_warn "No wireless interfaces auto-detected."
        cli_prompt "$__out_var" "Enter wireless interface manually (e.g., wlan0)" validate_interface \
            "Invalid interface name."
        return $?
    fi

    printf '  %bDetected Wireless Interfaces:%b\n' "${C_BOLD}" "${C_RESET}"
    local i
    for (( i = 0; i < ${#ifaces[@]}; i++ )); do
        printf '   %b[%d]%b %s\n' "${C_BCYAN}" $((i + 1)) "${C_RESET}" "$(get_wireless_interface_info "${ifaces[$i]}")"
    done
    local manual_idx=$(( ${#ifaces[@]} + 1 ))
    printf '   %b[%d]%b Enter interface name manually\n' "${C_BCYAN}" "$manual_idx" "${C_RESET}"
    printf '   %b[0]%b %bCancel%b\n\n' "${C_BYELLOW}" "${C_RESET}" "${C_DIM}" "${C_RESET}"

    local pick=""
    while true; do
        if ! read -rp "  ${C_CYAN}Select adapter${C_RESET} [1]: " pick; then
            return 1
        fi
        pick="${pick:-1}"
        if [[ "${pick,,}" == "q" || "$pick" == "0" ]]; then
            return 1
        fi
        if [[ "$pick" =~ ^[0-9]+$ ]]; then
            local num=$((10#$pick))
            if (( num >= 1 && num <= ${#ifaces[@]} )); then
                printf -v "$__out_var" '%s' "${ifaces[$((num - 1))]}"
                return 0
            elif (( num == manual_idx )); then
                cli_prompt "$__out_var" "Interface name" validate_interface "Invalid interface name."
                return $?
            fi
        fi
        log_warn "Select a number from 0 to ${manual_idx}."
    done
}
