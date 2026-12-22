#!/usr/bin/env bash
# ==============================================================================
# SimonSec - Zenity GUI UI Framework (Parrot OS MATE optimized)
# Clean Zenity dialogs, safe privilege escalation (pkexec/sudo), & pickers.
# ==============================================================================

[[ -n "${_SIMONSEC_UI_GUI_LOADED:-}" ]] && return 0
readonly _SIMONSEC_UI_GUI_LOADED=1

# Display a single-column Zenity list dialog. Prints selected item to stdout.
# Returns 0 if selected, non-zero if canceled/closed.
gui_menu() {
    local title="$1"
    local column="$2"
    shift 2
    zenity --list \
        --title="${SIMONSEC_NAME} - ${title}" \
        --column="$column" \
        --width=420 --height=360 \
        "$@" 2>/dev/null
}

gui_entry() {
    local title="$1"
    local text="$2"
    local default_val="${3:-}"
    zenity --entry \
        --title="${SIMONSEC_NAME} - ${title}" \
        --text="$text" \
        --entry-text="$default_val" \
        --width=420 2>/dev/null
}

gui_password() {
    local title="$1"
    local text="$2"
    zenity --password \
        --title="${SIMONSEC_NAME} - ${title}" \
        --text="$text" 2>/dev/null
}

gui_info() {
    local title="$1"
    local text="$2"
    zenity --info \
        --title="${SIMONSEC_NAME} - ${title}" \
        --text="$text" \
        --width=420 2>/dev/null || true
}

gui_error() {
    local title="$1"
    local text="$2"
    zenity --error \
        --title="${SIMONSEC_NAME} - ${title}" \
        --text="$text" \
        --width=420 2>/dev/null || true
}

gui_question() {
    local title="$1"
    local text="$2"
    zenity --question \
        --title="${SIMONSEC_NAME} - ${title}" \
        --text="$text" \
        --width=420 2>/dev/null
}

# Read text from stdin and show in a scrollable Zenity text-info dialog
gui_text_info() {
    local title="$1"
    local width="${2:-760}"
    local height="${3:-520}"
    zenity --text-info \
        --title="${SIMONSEC_NAME} - ${title}" \
        --font="Monospace 10" \
        --width="$width" --height="$height" 2>/dev/null || true
}

# Check a required tool in GUI mode and show a helpful error dialog if missing
gui_require_cmd() {
    local cmd="$1"
    local pkg="${2:-$1}"
    if ! has_cmd "$cmd"; then
        gui_error "Missing Tool" "Required tool '${cmd}' is not installed.\n\nInstall it on Parrot OS with:\nsudo apt update && sudo apt install -y ${pkg}"
        return 1
    fi
    return 0
}

# Run a privileged non-interactive command from GUI using pkexec (Parrot OS PolicyKit)
# or a Zenity password prompt with sudo -S if pkexec is unavailable.
gui_run_privileged() {
    if is_root; then
        "$@"
        return $?
    fi

    if has_cmd pkexec; then
        pkexec "$@"
        return $?
    fi

    local pass
    pass="$(gui_password "Authentication Required" "Enter sudo password to run:\n$*")" || return 1
    printf '%s\n' "$pass" | sudo -S -p "" "$@"
}

# Pick a wireless interface in Zenity (shows interface + info; falls back to all net ifaces)
gui_pick_wireless_iface() {
    local -a args=()
    local iface
    while IFS= read -r iface; do
        [[ -n "$iface" ]] && args+=("$iface" "$(get_wireless_interface_info "$iface")")
    done < <(list_wireless_interfaces)

    if [[ "${#args[@]}" -eq 0 ]]; then
        while IFS= read -r iface; do
            [[ -n "$iface" ]] && args+=("$iface" "Network interface")
        done < <(list_network_interfaces)
    fi

    if [[ "${#args[@]}" -eq 0 ]]; then
        gui_entry "Wireless Interface" "No interfaces auto-detected. Enter interface name (e.g., wlan0):"
        return $?
    fi

    zenity --list \
        --title="${SIMONSEC_NAME} - Select Wireless Interface" \
        --column="Interface" --column="Details" \
        --print-column=1 \
        --width=480 --height=320 \
        "${args[@]}" 2>/dev/null
}
