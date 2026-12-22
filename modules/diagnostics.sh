#!/usr/bin/env bash
# ==============================================================================
# SimonSec - System & Parrot OS Diagnostics Module
# ==============================================================================

[[ -n "${_SIMONSEC_MOD_DIAG_LOADED:-}" ]] && return 0
readonly _SIMONSEC_MOD_DIAG_LOADED=1

diag_collect_system_info() {
    local cpu="N/A" gpu="N/A" ram="N/A" uptime_str="N/A" ips="N/A"

    if has_cmd lscpu; then
        cpu="$(lscpu 2>/dev/null | awk -F: '/Model name/ { gsub(/^[ \t]+/, "", $2); print $2; exit }')"
    elif [[ -r /proc/cpuinfo ]]; then
        cpu="$(awk -F: '/model name/ { gsub(/^[ \t]+/, "", $2); print $2; exit }' /proc/cpuinfo)"
    fi

    if has_cmd lspci; then
        gpu="$(lspci 2>/dev/null | grep -iE 'vga|3d|display' | sed 's/^[^:]*: //' | paste -sd '; ' -)"
    fi
    [[ -z "$gpu" ]] && gpu="N/A"

    if has_cmd free; then
        ram="$(free -h 2>/dev/null | awk '/^Mem:/ { printf "%s used / %s total (avail: %s)", $3, $2, $7 }')"
    fi

    if has_cmd uptime; then
        uptime_str="$(uptime -p 2>/dev/null || uptime)"
    fi

    if has_cmd hostname; then
        ips="$(hostname -I 2>/dev/null | xargs || true)"
    fi
    [[ -z "$ips" ]] && ips="N/A"

    cat <<EOF
=== System Overview ===
OS           : ${OS_NAME}
Parrot Mode  : $( [[ "$IS_PARROT" -eq 1 ]] && echo "Yes (Native Parrot OS)" || echo "Compatibility Mode" )
Kernel       : $(uname -srmo 2>/dev/null || uname -a)
User / Host  : $(id -un)@$(hostname 2>/dev/null || echo "unknown")
Uptime       : ${uptime_str}

=== Hardware ===
CPU          : ${cpu:-N/A}
GPU          : ${gpu:-N/A}
Memory       : ${ram:-N/A}

=== Storage ===
$(df -h -x tmpfs -x devtmpfs -x squashfs 2>/dev/null | awk 'NR==1 || /^\//' || df -h)

=== Network ===
Local IP(s)  : ${ips}
EOF

    if has_cmd ip; then
        printf '\nInterfaces:\n'
        ip -br addr 2>/dev/null || true
    fi

    printf '\n=== Wireless Adapters ===\n'
    local wlist
    wlist="$(list_wireless_interfaces)"
    if [[ -n "$wlist" ]]; then
        local iface
        while IFS= read -r iface; do
            [[ -n "$iface" ]] && printf '  - %s\n' "$(get_wireless_interface_info "$iface")"
        done <<<"$wlist"
    else
        printf '  No wireless adapters detected.\n'
    fi

    if has_cmd anonsurf; then
        printf '\n=== Parrot AnonSurf ===\n'
        anonsurf status 2>&1 || true
    fi
}

diag_menu_cli() {
    while true; do
        cli_header "Main Menu > Diagnostics"
        cli_menu "System & Parrot OS Diagnostics" "Back to Main Menu" \
            "Full System & Hardware Report" \
            "Dependency & Tool Health Check" \
            "Network & Wireless Interfaces"

        case "$MENU_CHOICE" in
            0) return 0 ;;
            1)
                printf '\n'
                diag_collect_system_info
                cli_pause
                ;;
            2)
                printf '\n'
                check_dependencies_report
                cli_pause
                ;;
            3)
                printf '\n'
                log_info "Network interfaces:"
                if has_cmd ip; then
                    ip -br addr
                    printf '\n'
                    log_info "Routing table:"
                    ip route
                elif has_cmd ifconfig; then
                    ifconfig
                else
                    log_warn "Neither 'ip' nor 'ifconfig' is available."
                fi
                printf '\n'
                log_info "Wireless interfaces:"
                local wlist iface
                wlist="$(list_wireless_interfaces)"
                if [[ -n "$wlist" ]]; then
                    while IFS= read -r iface; do
                        [[ -n "$iface" ]] && printf '  - %s\n' "$(get_wireless_interface_info "$iface")"
                    done <<<"$wlist"
                else
                    log_warn "No wireless interfaces detected."
                fi
                cli_pause
                ;;
        esac
    done
}

diag_menu_gui() {
    local choice
    while true; do
        choice="$(gui_menu "Diagnostics" "Diagnostics Action" \
            "Full System & Hardware Report" \
            "Dependency & Tool Health Check" \
            "Network & Wireless Interfaces")" || return 0

        case "$choice" in
            "Full System & Hardware Report")
                diag_collect_system_info | gui_text_info "System Report" 820 580
                ;;
            "Dependency & Tool Health Check")
                NO_COLOR=1 bash -c "source '${SIMONSEC_ROOT}/lib/common.sh'; check_dependencies_report" \
                    | gui_text_info "Dependency Check" 760 520
                ;;
            "Network & Wireless Interfaces")
                {
                    echo "=== Network Interfaces ==="
                    if has_cmd ip; then
                        ip -br addr
                        echo ""
                        echo "=== Default Routes ==="
                        ip route
                    elif has_cmd ifconfig; then
                        ifconfig
                    fi
                    echo ""
                    echo "=== Wireless Adapters ==="
                    local wlist iface
                    wlist="$(list_wireless_interfaces)"
                    if [[ -n "$wlist" ]]; then
                        while IFS= read -r iface; do
                            [[ -n "$iface" ]] && echo "  - $(get_wireless_interface_info "$iface")"
                        done <<<"$wlist"
                    else
                        echo "  No wireless adapters detected."
                    fi
                } | gui_text_info "Network & Wireless Status" 760 520
                ;;
        esac
    done
}
