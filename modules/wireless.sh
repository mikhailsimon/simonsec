#!/usr/bin/env bash
# ==============================================================================
# SimonSec - Wireless Security Auditing Module (Parrot OS Ready)
# Supports modern iw + aircrack-ng + mdk4/mdk3 + monitor mode recovery.
# ==============================================================================

[[ -n "${_SIMONSEC_MOD_WIFI_LOADED:-}" ]] && return 0
readonly _SIMONSEC_MOD_WIFI_LOADED=1

wifi_list_adapters_report() {
    printf '=== Wireless Adapters ===\n'
    local wlist iface
    wlist="$(list_wireless_interfaces)"
    if [[ -n "$wlist" ]]; then
        while IFS= read -r iface; do
            [[ -n "$iface" ]] && printf '  - %s\n' "$(get_wireless_interface_info "$iface")"
        done <<<"$wlist"
    else
        printf '  No wireless interfaces detected.\n'
    fi

    if has_cmd iw; then
        printf '\n=== iw dev ===\n'
        iw dev 2>&1 || true
    elif has_cmd iwconfig; then
        printf '\n=== iwconfig ===\n'
        iwconfig 2>&1 || true
    fi

    if has_cmd airmon-ng; then
        printf '\n=== airmon-ng ===\n'
        if is_root; then
            airmon-ng 2>&1 || true
        else
            printf '  (Run as root/sudo for chipset & driver details from airmon-ng)\n'
        fi
    fi
}

wifi_set_channel_cmd() {
    local iface="$1"
    local chan="$2"
    if has_cmd iw; then
        run_privileged iw dev "$iface" set channel "$chan"
    elif has_cmd iwconfig; then
        run_privileged iwconfig "$iface" channel "$chan"
    else
        log_err "Neither 'iw' nor 'iwconfig' is installed."
        return 1
    fi
}

# ------------------------------------------------------------------------------
# CLI: Airodump-ng Submenu
# ------------------------------------------------------------------------------
wifi_airodump_cli() {
    require_cmd airodump-ng aircrack-ng || { cli_pause; return 1; }

    while true; do
        cli_header "Main Menu > Wireless Toolkit > Airodump-ng"
        cli_menu "Airodump-ng Wireless Scanner" "Back to Wireless Toolkit" \
            "Scan All Nearby Networks" \
            "Filter by ESSID (Network Name)" \
            "Filter by BSSID (Access Point MAC)" \
            "Capture WPA Handshake (BSSID + Channel + Save)"

        case "$MENU_CHOICE" in
            0) return 0 ;;
            1)
                local iface=""
                cli_pick_wireless_iface iface || continue
                log_info "Starting airodump-ng on ${iface} (Press Ctrl+C to stop)..."
                run_interruptible run_privileged airodump-ng "$iface"
                cli_pause
                ;;
            2)
                local iface="" essid=""
                cli_pick_wireless_iface iface || continue
                cli_prompt essid "Target ESSID" validate_non_empty "ESSID cannot be empty." || continue
                log_info "Scanning ESSID '${essid}' on ${iface} (Press Ctrl+C to stop)..."
                run_interruptible run_privileged airodump-ng --essid "$essid" "$iface"
                cli_pause
                ;;
            3)
                local iface="" bssid=""
                cli_pick_wireless_iface iface || continue
                cli_prompt bssid "Target BSSID (AA:BB:CC:DD:EE:FF)" validate_mac \
                    "Invalid MAC format. Expected AA:BB:CC:DD:EE:FF." || continue
                log_info "Scanning BSSID '${bssid}' on ${iface} (Press Ctrl+C to stop)..."
                run_interruptible run_privileged airodump-ng --bssid "$bssid" "$iface"
                cli_pause
                ;;
            4)
                local iface="" bssid="" chan="" cap_name=""
                cli_pick_wireless_iface iface || continue
                cli_prompt bssid "Target BSSID (AA:BB:CC:DD:EE:FF)" validate_mac \
                    "Invalid MAC format. Expected AA:BB:CC:DD:EE:FF." || continue
                cli_prompt chan "Target Channel (1-196)" validate_channel \
                    "Enter a valid channel number (1-196)." || continue
                cli_prompt cap_name "Capture filename prefix" validate_interface \
                    "Use letters, numbers, dashes, or underscores." "capture_$(date +%Y%m%d_%H%M%S)" || continue

                local cap_dir="${HOME}/simonsec-captures"
                mkdir -p "$cap_dir"
                local cap_path="${cap_dir}/${cap_name}"
                log_info "Capturing on ${iface} (BSSID ${bssid}, ch ${chan}) -> ${cap_path}*.cap"
                run_interruptible run_privileged airodump-ng --bssid "$bssid" -c "$chan" -w "$cap_path" "$iface"
                log_ok "Capture files saved in: ${cap_dir}"
                cli_pause
                ;;
        esac
    done
}

# ------------------------------------------------------------------------------
# CLI: Deauth & Packet Injection (aireplay-ng) Submenu
# ------------------------------------------------------------------------------
wifi_deauth_cli() {
    require_cmd aireplay-ng aircrack-ng || { cli_pause; return 1; }

    while true; do
        cli_header "Main Menu > Wireless Toolkit > Deauth & Injection"
        cli_menu "Aireplay-ng Injection & Deauthentication" "Back to Wireless Toolkit" \
            "Packet Injection Test (aireplay-ng -9)" \
            "Deauth by ESSID" \
            "Deauth by ESSID + Client MAC" \
            "Deauth by BSSID" \
            "Deauth by BSSID + Client MAC"

        case "$MENU_CHOICE" in
            0) return 0 ;;
            1)
                local iface=""
                cli_pick_wireless_iface iface || continue
                log_info "Testing packet injection on ${iface}..."
                run_interruptible run_privileged aireplay-ng -9 "$iface"
                cli_pause
                ;;
            2|3|4|5)
                local iface="" target="" client="" chan="" count=""
                cli_pick_wireless_iface iface || continue

                if (( MENU_CHOICE == 2 || MENU_CHOICE == 3 )); then
                    cli_prompt target "Target ESSID" validate_non_empty "ESSID cannot be empty." || continue
                else
                    cli_prompt target "Target AP BSSID (AA:BB:CC:DD:EE:FF)" validate_mac \
                        "Invalid MAC format. Expected AA:BB:CC:DD:EE:FF." || continue
                fi

                if (( MENU_CHOICE == 3 || MENU_CHOICE == 5 )); then
                    cli_prompt client "Client MAC (AA:BB:CC:DD:EE:FF)" validate_mac \
                        "Invalid client MAC format. Expected AA:BB:CC:DD:EE:FF." || continue
                fi

                cli_prompt chan "Target Channel (1-196)" validate_channel \
                    "Enter a valid WiFi channel (1-196)." || continue
                cli_prompt count "Deauth packet count (0 = continuous)" validate_uint \
                    "Enter 0 or a positive integer." "0" || continue

                log_info "Locking ${iface} to channel ${chan}..."
                if ! wifi_set_channel_cmd "$iface" "$chan"; then
                    log_warn "Failed to set channel ${chan}; continuing anyway."
                fi

                local -a cmd=(aireplay-ng --deauth "$count")
                if (( MENU_CHOICE == 2 || MENU_CHOICE == 3 )); then
                    cmd+=(-e "$target")
                else
                    cmd+=(-a "$target")
                fi
                [[ -n "$client" ]] && cmd+=(-c "$client")
                cmd+=("$iface")

                log_info "Launching: sudo ${cmd[*]} (Press Ctrl+C to stop)"
                run_interruptible run_privileged "${cmd[@]}"
                cli_pause
                ;;
        esac
    done
}

# ------------------------------------------------------------------------------
# CLI: Wireless Main Menu
# ------------------------------------------------------------------------------
wifi_menu_cli() {
    while true; do
        cli_header "Main Menu > Wireless Toolkit"
        cli_menu "Wireless Security Auditing (Parrot OS)" "Back to Main Menu" \
            "List Wireless Adapters & Modes" \
            "Enable Monitor Mode (airmon-ng start)" \
            "Disable Monitor Mode & Restore WiFi" \
            "Set Wireless Channel" \
            "Airodump-ng Scanner & Capture" \
            "Deauth & Injection (aireplay-ng)" \
            "Beacon Flooding (mdk4 / mdk3)"

        case "$MENU_CHOICE" in
            0) return 0 ;;
            1)
                printf '\n'
                wifi_list_adapters_report
                cli_pause
                ;;
            2)
                require_cmd airmon-ng aircrack-ng || { cli_pause; continue; }
                local iface=""
                cli_pick_wireless_iface iface || continue
                printf '\n'
                if cli_confirm "Stop interfering processes (airmon-ng check kill)? Recommended on Parrot OS." "y"; then
                    run_privileged airmon-ng check kill
                fi
                log_info "Enabling monitor mode on ${iface}..."
                run_privileged airmon-ng start "$iface"
                printf '\n'
                log_ok "Current wireless interfaces:"
                local w
                while IFS= read -r w; do
                    [[ -n "$w" ]] && printf '  - %s\n' "$(get_wireless_interface_info "$w")"
                done < <(list_wireless_interfaces)
                cli_pause
                ;;
            3)
                require_cmd airmon-ng aircrack-ng || { cli_pause; continue; }
                local iface=""
                cli_pick_wireless_iface iface || continue
                printf '\n'
                log_info "Stopping monitor mode on ${iface}..."
                run_privileged airmon-ng stop "$iface"
                if has_cmd systemctl && cli_confirm "Restart NetworkManager to restore normal WiFi?" "y"; then
                    run_privileged systemctl restart NetworkManager
                    log_ok "NetworkManager restarted."
                fi
                cli_pause
                ;;
            4)
                local iface="" chan=""
                cli_pick_wireless_iface iface || continue
                cli_prompt chan "Channel (1-196)" validate_channel "Enter a valid channel (1-196)." || continue
                if wifi_set_channel_cmd "$iface" "$chan"; then
                    log_ok "${iface} set to channel ${chan}."
                else
                    log_err "Failed to set channel ${chan} on ${iface}."
                fi
                cli_pause
                ;;
            5)
                wifi_airodump_cli
                ;;
            6)
                wifi_deauth_cli
                ;;
            7)
                local mdk_bin=""
                if ! mdk_bin="$(detect_mdk_tool)"; then
                    log_err "Neither 'mdk4' nor 'mdk3' is installed."
                    log_info "Install on Parrot OS with: ${C_BOLD}sudo apt update && sudo apt install -y mdk4${C_RESET}"
                    cli_pause
                    continue
                fi
                local iface="" custom_ssid=""
                cli_pick_wireless_iface iface || continue
                printf '\n'
                read -rp "  ${C_CYAN}Custom ESSID${C_RESET} ${C_DIM}[leave blank for random SSIDs]${C_RESET}: " custom_ssid || continue
                if [[ -n "$custom_ssid" ]]; then
                    log_info "Starting ${mdk_bin} beacon flood on ${iface} with ESSID '${custom_ssid}' (Ctrl+C to stop)..."
                    run_interruptible run_privileged "$mdk_bin" "$iface" b -n "$custom_ssid"
                else
                    log_info "Starting ${mdk_bin} random beacon flood on ${iface} (Ctrl+C to stop)..."
                    run_interruptible run_privileged "$mdk_bin" "$iface" b
                fi
                cli_pause
                ;;
        esac
    done
}

# ------------------------------------------------------------------------------
# GUI: Wireless Menus (Zenity + Parrot Terminal)
# ------------------------------------------------------------------------------
wifi_airodump_gui() {
    gui_require_cmd airodump-ng aircrack-ng || return 1
    local choice
    while true; do
        choice="$(gui_menu "Airodump-ng" "Airodump-ng Mode" \
            "Scan All Nearby Networks" \
            "Filter by ESSID" \
            "Filter by BSSID" \
            "Capture Handshake (BSSID + Channel)")" || return 0

        local iface=""
        iface="$(gui_pick_wireless_iface)" || continue
        [[ -z "$iface" ]] && continue

        case "$choice" in
            "Scan All Nearby Networks")
                launch_in_terminal "Airodump-ng: ${iface}" sudo airodump-ng "$iface"
                ;;
            "Filter by ESSID")
                local essid=""
                essid="$(gui_entry "Airodump-ng ESSID" "Enter target ESSID:")" || continue
                validate_non_empty "$essid" || { gui_error "Invalid Input" "ESSID cannot be empty."; continue; }
                launch_in_terminal "Airodump-ng ESSID: ${essid}" sudo airodump-ng --essid "$essid" "$iface"
                ;;
            "Filter by BSSID")
                local bssid=""
                bssid="$(gui_entry "Airodump-ng BSSID" "Enter target BSSID (AA:BB:CC:DD:EE:FF):")" || continue
                validate_mac "$bssid" || { gui_error "Invalid MAC" "Expected format AA:BB:CC:DD:EE:FF."; continue; }
                launch_in_terminal "Airodump-ng BSSID: ${bssid}" sudo airodump-ng --bssid "$bssid" "$iface"
                ;;
            "Capture Handshake (BSSID + Channel)")
                local bssid="" chan="" cap_dir="${HOME}/simonsec-captures"
                bssid="$(gui_entry "Capture Handshake" "Target BSSID (AA:BB:CC:DD:EE:FF):")" || continue
                validate_mac "$bssid" || { gui_error "Invalid MAC" "Expected format AA:BB:CC:DD:EE:FF."; continue; }
                chan="$(gui_entry "Capture Handshake" "Target Channel (1-196):")" || continue
                validate_channel "$chan" || { gui_error "Invalid Channel" "Enter a number from 1 to 196."; continue; }
                mkdir -p "$cap_dir"
                local cap_path="${cap_dir}/capture_$(date +%Y%m%d_%H%M%S)"
                launch_in_terminal "Capture: ${bssid}" sudo airodump-ng --bssid "$bssid" -c "$chan" -w "$cap_path" "$iface"
                ;;
        esac
    done
}

wifi_deauth_gui() {
    gui_require_cmd aireplay-ng aircrack-ng || return 1
    local choice
    while true; do
        choice="$(gui_menu "Deauth & Injection" "Aireplay-ng Mode" \
            "Packet Injection Test (-9)" \
            "Deauth (ESSID)" \
            "Deauth (ESSID + Client)" \
            "Deauth (BSSID)" \
            "Deauth (BSSID + Client)")" || return 0

        local iface=""
        iface="$(gui_pick_wireless_iface)" || continue
        [[ -z "$iface" ]] && continue

        if [[ "$choice" == "Packet Injection Test (-9)" ]]; then
            launch_in_terminal "Injection Test: ${iface}" sudo aireplay-ng -9 "$iface"
            continue
        fi

        local target="" client="" chan="" count=""
        if [[ "$choice" == *ESSID* ]]; then
            target="$(gui_entry "Deauth Target" "Enter target ESSID:")" || continue
            validate_non_empty "$target" || { gui_error "Invalid Input" "ESSID cannot be empty."; continue; }
        else
            target="$(gui_entry "Deauth Target" "Enter target AP BSSID (AA:BB:CC:DD:EE:FF):")" || continue
            validate_mac "$target" || { gui_error "Invalid MAC" "Expected format AA:BB:CC:DD:EE:FF."; continue; }
        fi

        if [[ "$choice" == *Client* ]]; then
            client="$(gui_entry "Client MAC" "Enter client MAC (AA:BB:CC:DD:EE:FF):")" || continue
            validate_mac "$client" || { gui_error "Invalid MAC" "Expected format AA:BB:CC:DD:EE:FF."; continue; }
        fi

        chan="$(gui_entry "WiFi Channel" "Target Channel (1-196):")" || continue
        validate_channel "$chan" || { gui_error "Invalid Channel" "Enter a number from 1 to 196."; continue; }
        count="$(gui_entry "Packet Count" "Deauth packet count (0 = continuous):" "0")" || continue
        validate_uint "$count" || { gui_error "Invalid Count" "Enter 0 or a positive number."; continue; }

        local ch_cmd="iw dev $(printf '%q' "$iface") set channel $(printf '%q' "$chan") 2>/dev/null || iwconfig $(printf '%q' "$iface") channel $(printf '%q' "$chan")"
        local -a ap_cmd=(aireplay-ng --deauth "$count")
        if [[ "$choice" == *ESSID* ]]; then
            ap_cmd+=(-e "$target")
        else
            ap_cmd+=(-a "$target")
        fi
        [[ -n "$client" ]] && ap_cmd+=(-c "$client")
        ap_cmd+=("$iface")

        local ap_str="" a
        for a in "${ap_cmd[@]}"; do ap_str+="$(printf '%q ' "$a")"; done
        launch_in_terminal "Deauth: ${target}" sudo bash -c "${ch_cmd}; ${ap_str}"
    done
}

wifi_menu_gui() {
    local choice
    while true; do
        choice="$(gui_menu "Wireless Toolkit" "Wireless Action" \
            "List Wireless Adapters" \
            "Enable Monitor Mode" \
            "Disable Monitor Mode & Restore WiFi" \
            "Set Wireless Channel" \
            "Airodump-ng Scanner" \
            "Deauth & Injection" \
            "Beacon Flooding (mdk4/mdk3)")" || return 0

        case "$choice" in
            "List Wireless Adapters")
                wifi_list_adapters_report | gui_text_info "Wireless Adapters" 760 500
                ;;
            "Enable Monitor Mode")
                gui_require_cmd airmon-ng aircrack-ng || continue
                local iface=""
                iface="$(gui_pick_wireless_iface)" || continue
                if gui_question "Monitor Mode" "Run 'airmon-ng check kill' before enabling monitor mode on ${iface}?\n(Recommended on Parrot OS)"; then
                    launch_in_terminal "Monitor Mode: ${iface}" sudo bash -c "airmon-ng check kill && airmon-ng start $(printf '%q' "$iface")"
                else
                    launch_in_terminal "Monitor Mode: ${iface}" sudo airmon-ng start "$iface"
                fi
                ;;
            "Disable Monitor Mode & Restore WiFi")
                gui_require_cmd airmon-ng aircrack-ng || continue
                local iface=""
                iface="$(gui_pick_wireless_iface)" || continue
                launch_in_terminal "Restore WiFi: ${iface}" sudo bash -c "airmon-ng stop $(printf '%q' "$iface") && systemctl restart NetworkManager"
                ;;
            "Set Wireless Channel")
                local iface="" chan=""
                iface="$(gui_pick_wireless_iface)" || continue
                chan="$(gui_entry "Set Channel" "Enter channel (1-196) for ${iface}:")" || continue
                validate_channel "$chan" || { gui_error "Invalid Channel" "Channel must be 1 to 196."; continue; }
                if has_cmd iw; then
                    if gui_run_privileged iw dev "$iface" set channel "$chan"; then
                        gui_info "Channel Set" "${iface} has been set to channel ${chan}."
                    else
                        gui_error "Channel Set" "Failed to set channel ${chan} on ${iface}."
                    fi
                elif has_cmd iwconfig; then
                    if gui_run_privileged iwconfig "$iface" channel "$chan"; then
                        gui_info "Channel Set" "${iface} has been set to channel ${chan}."
                    else
                        gui_error "Channel Set" "Failed to set channel ${chan} on ${iface}."
                    fi
                else
                    gui_error "Missing Tool" "Install 'iw' or 'wireless-tools' to set channels."
                fi
                ;;
            "Airodump-ng Scanner")
                wifi_airodump_gui
                ;;
            "Deauth & Injection")
                wifi_deauth_gui
                ;;
            "Beacon Flooding (mdk4/mdk3)")
                local mdk_bin=""
                if ! mdk_bin="$(detect_mdk_tool)"; then
                    gui_error "Missing Tool" "Neither 'mdk4' nor 'mdk3' is installed.\n\nInstall on Parrot OS with:\nsudo apt update && sudo apt install -y mdk4"
                    continue
                fi
                local iface=""
                iface="$(gui_pick_wireless_iface)" || continue
                launch_in_terminal "Beacon Flood (${mdk_bin}): ${iface}" sudo "$mdk_bin" "$iface" b
                ;;
        esac
    done
}
