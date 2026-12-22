#!/usr/bin/env bash
# ==============================================================================
# SimonSec - Networking & Recon Module (Parrot OS Ready)
# ==============================================================================

[[ -n "${_SIMONSEC_MOD_NET_LOADED:-}" ]] && return 0
readonly _SIMONSEC_MOD_NET_LOADED=1

net_local_ip_report() {
    printf '=== Local Network Interfaces ===\n'
    if has_cmd ip; then
        ip -br addr
        printf '\n=== Routing Table ===\n'
        ip route
    elif has_cmd ifconfig; then
        ifconfig
    else
        printf 'Neither ip nor ifconfig is installed.\n'
    fi

    printf '\n=== Current TTL / Hop Limit ===\n'
    local v4_ttl="N/A" v6_hop="N/A"
    [[ -r /proc/sys/net/ipv4/ip_default_ttl ]] && v4_ttl="$(cat /proc/sys/net/ipv4/ip_default_ttl)"
    [[ -r /proc/sys/net/ipv6/conf/default/hop_limit ]] && v6_hop="$(cat /proc/sys/net/ipv6/conf/default/hop_limit)"
    printf 'IPv4 Default TTL       : %s\n' "$v4_ttl"
    printf 'IPv6 Default Hop Limit : %s\n' "$v6_hop"
}

net_ip_lookup() {
    local target="${1:-}"
    local url="http://ip-api.com/json/${target}?fields=status,message,query,country,regionName,city,zip,lat,lon,timezone,isp,org,as,mobile,proxy,hosting"
    local raw
    if ! raw="$(curl -fsS --max-time 10 "$url" 2>&1)"; then
        printf 'Lookup failed: %s\n' "$raw"
        return 1
    fi

    if has_cmd jq; then
        jq -r '
            if .status == "fail" then
                "Error: \(.message // "Lookup failed") (\(.query // ""))"
            else
                "IP / Query  : \(.query)",
                "Country     : \(.country)",
                "Region/City : \(.regionName), \(.city) (\(.zip))",
                "Coordinates : \(.lat), \(.lon)",
                "Timezone    : \(.timezone)",
                "ISP         : \(.isp)",
                "Org         : \(.org)",
                "AS          : \(.as)",
                "Mobile/Proxy: mobile=\(.mobile), proxy=\(.proxy), hosting=\(.hosting)"
            end
        ' <<<"$raw"
    elif has_cmd python3; then
        python3 -c '
import json, sys
d = json.loads(sys.stdin.read())
if d.get("status") == "fail":
    print(f"Error: {d.get(\"message\", \"Lookup failed\")} ({d.get(\"query\", \"\")})")
else:
    for k, label in [("query","IP / Query"),("country","Country"),("regionName","Region"),("city","City"),("timezone","Timezone"),("isp","ISP"),("org","Org"),("as","AS"),("proxy","Proxy"),("hosting","Hosting")]:
        print(f"{label:<12}: {d.get(k, \"N/A\")}")
' <<<"$raw"
    else
        printf '%s\n' "$raw"
    fi
}

net_apply_ttl_cli() {
    local ttl="$1"
    log_info "Setting IPv4 TTL and IPv6 hop limit to ${ttl}..."
    run_privileged sysctl -w "net.ipv4.ip_default_ttl=${ttl}"
    run_privileged sysctl -w "net.ipv6.conf.default.hop_limit=${ttl}"
    run_privileged sysctl -w "net.ipv6.conf.all.hop_limit=${ttl}" 2>/dev/null || true
    log_ok "TTL updated to ${ttl}."
}

net_ttl_menu_cli() {
    while true; do
        cli_header "Main Menu > Networking > TTL Control"
        local v4_ttl="?" v6_hop="?"
        [[ -r /proc/sys/net/ipv4/ip_default_ttl ]] && v4_ttl="$(cat /proc/sys/net/ipv4/ip_default_ttl)"
        [[ -r /proc/sys/net/ipv6/conf/default/hop_limit ]] && v6_hop="$(cat /proc/sys/net/ipv6/conf/default/hop_limit)"
        printf '  %bCurrent IPv4 TTL:%b %s   |   %bIPv6 Hop Limit:%b %s\n\n' \
            "${C_DIM}" "${C_RESET}" "$v4_ttl" "${C_DIM}" "${C_RESET}" "$v6_hop"

        cli_menu "Internet TTL Control" "Back to Networking" \
            "Bypass Hotspot TTL (Set to 65)" \
            "Restore Default Linux TTL (Set to 64)" \
            "Set Custom TTL Value"

        case "$MENU_CHOICE" in
            0) return 0 ;;
            1)
                printf '\n'
                net_apply_ttl_cli 65
                cli_pause
                ;;
            2)
                printf '\n'
                net_apply_ttl_cli 64
                cli_pause
                ;;
            3)
                printf '\n'
                local custom_ttl=""
                if cli_prompt custom_ttl "Enter TTL value (1-255)" validate_uint "Enter a valid number (1-255)."; then
                    if (( 10#$custom_ttl >= 1 && 10#$custom_ttl <= 255 )); then
                        net_apply_ttl_cli "$custom_ttl"
                    else
                        log_warn "TTL must be between 1 and 255."
                    fi
                    cli_pause
                fi
                ;;
        esac
    done
}

net_nmap_menu_cli() {
    require_cmd nmap nmap || { cli_pause; return 1; }

    while true; do
        cli_header "Main Menu > Networking > Nmap Scanner"
        cli_menu "Nmap Scan Presets" "Back to Networking" \
            "Quick Scan (Top 100 Ports: -T4 -F)" \
            "Service & OS Detection (-v -sV -O)" \
            "Full TCP Port Scan (-p- -T4)" \
            "Host Discovery / Ping Sweep (-sn)" \
            "Custom Nmap Scan"

        case "$MENU_CHOICE" in
            0) return 0 ;;
            1|2|3|4|5)
                printf '\n'
                local target=""
                cli_prompt target "Target IP, CIDR, or Domain" validate_host_or_ip \
                    "Enter a valid IP, CIDR (e.g. 192.168.1.0/24), or domain." || continue

                printf '\n'
                case "$MENU_CHOICE" in
                    1)
                        log_info "Running quick scan against ${target}..."
                        run_interruptible nmap -T4 -F -- "$target"
                        ;;
                    2)
                        log_info "Running OS & service detection against ${target} (requires sudo)..."
                        run_interruptible run_privileged nmap -v -sV -O -- "$target"
                        ;;
                    3)
                        log_info "Running full port scan against ${target}..."
                        run_interruptible nmap -p- -T4 -- "$target"
                        ;;
                    4)
                        log_info "Running host discovery on ${target}..."
                        run_interruptible nmap -sn -- "$target"
                        ;;
                    5)
                        local flags=""
                        cli_prompt flags "Nmap flags (e.g. -sC -sV -p 80,443)" validate_non_empty "Enter Nmap flags." || continue
                        local -a flag_arr=()
                        read -ra flag_arr <<<"$flags"
                        log_info "Running: sudo nmap ${flag_arr[*]} ${target}"
                        run_interruptible run_privileged nmap "${flag_arr[@]}" -- "$target"
                        ;;
                esac
                cli_pause
                ;;
        esac
    done
}

net_ssh_cli() {
    require_cmd ssh openssh-client || { cli_pause; return 1; }
    printf '\n'
    local host="" user="" port=""
    cli_prompt host "Server IP or Domain" validate_host_or_ip "Enter a valid IP or domain." || return 0
    cli_prompt user "Username" validate_non_empty "Enter a username." "$(id -un)" || return 0
    cli_prompt port "SSH Port" validate_port "Enter a valid port (1-65535)." "22" || return 0

    if has_cmd sshpass && cli_confirm "Use password authentication via sshpass? (No = key / interactive SSH)" "n"; then
        local pass=""
        cli_prompt_password pass "SSH Password" || return 0
        log_info "Connecting to ${user}@${host}:${port}..."
        # Pass password through environment variable so it never appears in process args
        SSHPASS="$pass" run_interruptible sshpass -e ssh -p "$port" "${user}@${host}"
        unset pass
    else
        log_info "Connecting to ${user}@${host}:${port}..."
        run_interruptible ssh -p "$port" "${user}@${host}"
    fi
    cli_pause
}

net_anonsurf_menu_cli() {
    if ! has_cmd anonsurf; then
        printf '\n'
        log_warn "Parrot OS 'anonsurf' is not installed on this system."
        log_info "On Parrot OS, install it with: ${C_BOLD}sudo apt update && sudo apt install -y anonsurf${C_RESET}"
        cli_pause
        return 0
    fi

    while true; do
        cli_header "Main Menu > Networking > Parrot AnonSurf"
        cli_menu "Parrot OS AnonSurf (Tor Routing)" "Back to Networking" \
            "Check AnonSurf Status" \
            "Start AnonSurf (Route Traffic Through Tor)" \
            "Stop AnonSurf" \
            "Change Tor Identity (New Exit Node)" \
            "Show Current Public IP (myip)"

        case "$MENU_CHOICE" in
            0) return 0 ;;
            1) printf '\n'; run_interruptible anonsurf status; cli_pause ;;
            2) printf '\n'; run_interruptible run_privileged anonsurf start; cli_pause ;;
            3) printf '\n'; run_interruptible run_privileged anonsurf stop; cli_pause ;;
            4) printf '\n'; run_interruptible run_privileged anonsurf change; cli_pause ;;
            5) printf '\n'; run_interruptible anonsurf myip; cli_pause ;;
        esac
    done
}

net_menu_cli() {
    while true; do
        cli_header "Main Menu > Networking"
        cli_menu "Networking & Recon Toolkit" "Back to Main Menu" \
            "Local IP, Interfaces & Routes" \
            "Internet TTL Control (Bypass / Restore)" \
            "Track IP / Domain Geolocation" \
            "SSH to Remote Server" \
            "Nmap Network Scanner" \
            "Parrot OS AnonSurf (Tor Privacy)"

        case "$MENU_CHOICE" in
            0) return 0 ;;
            1)
                printf '\n'
                net_local_ip_report
                cli_pause
                ;;
            2)
                net_ttl_menu_cli
                ;;
            3)
                require_cmd curl curl || { cli_pause; continue; }
                printf '\n'
                local target=""
                read -rp "  ${C_CYAN}IP or Domain${C_RESET} ${C_DIM}[leave blank for your public IP]${C_RESET}: " target || continue
                if [[ -n "$target" ]] && ! validate_host_or_ip "$target"; then
                    log_warn "Invalid IP address or domain name."
                    cli_pause
                    continue
                fi
                printf '\n'
                log_info "Querying ip-api.com..."
                net_ip_lookup "$target"
                cli_pause
                ;;
            4)
                net_ssh_cli
                ;;
            5)
                net_nmap_menu_cli
                ;;
            6)
                net_anonsurf_menu_cli
                ;;
        esac
    done
}

net_menu_gui() {
    local choice
    while true; do
        choice="$(gui_menu "Networking" "Networking Action" \
            "Local IP & Interfaces" \
            "Bypass Internet TTL (Set 65)" \
            "Restore Default TTL (Set 64)" \
            "Track IP / Domain Geolocation" \
            "SSH to Server" \
            "Nmap Scanner" \
            "Parrot AnonSurf Status")" || return 0

        case "$choice" in
            "Local IP & Interfaces")
                net_local_ip_report | gui_text_info "Local IP & Interfaces" 760 500
                ;;
            "Bypass Internet TTL (Set 65)")
                if gui_run_privileged sysctl -w net.ipv4.ip_default_ttl=65 net.ipv6.conf.default.hop_limit=65 >/dev/null 2>&1; then
                    gui_info "TTL Control" "TTL bypassed successfully (IPv4 & IPv6 set to 65)."
                else
                    gui_error "TTL Control" "Failed to update TTL. Check administrator privileges."
                fi
                ;;
            "Restore Default TTL (Set 64)")
                if gui_run_privileged sysctl -w net.ipv4.ip_default_ttl=64 net.ipv6.conf.default.hop_limit=64 >/dev/null 2>&1; then
                    gui_info "TTL Control" "Default TTL restored (IPv4 & IPv6 set to 64)."
                else
                    gui_error "TTL Control" "Failed to restore TTL."
                fi
                ;;
            "Track IP / Domain Geolocation")
                gui_require_cmd curl curl || continue
                local target=""
                target="$(gui_entry "IP Geolocation" "Enter IP address or domain (leave blank for your public IP):")" || continue
                if [[ -n "$target" ]] && ! validate_host_or_ip "$target"; then
                    gui_error "Invalid Input" "Please enter a valid IP address or domain."
                    continue
                fi
                net_ip_lookup "$target" | gui_text_info "IP Geolocation: ${target:-Public IP}" 640 420
                ;;
            "SSH to Server")
                gui_require_cmd ssh openssh-client || continue
                local host="" user="" port=""
                host="$(gui_entry "SSH to Server" "Server IP address or domain:")" || continue
                if ! validate_host_or_ip "$host"; then
                    gui_error "Invalid Input" "Invalid host or IP."
                    continue
                fi
                user="$(gui_entry "SSH to Server" "Username:" "$(id -un)")" || continue
                port="$(gui_entry "SSH to Server" "SSH Port:" "22")" || continue
                if ! validate_port "$port"; then
                    gui_error "Invalid Port" "Port must be between 1 and 65535."
                    continue
                fi
                # Open SSH directly in Parrot's terminal for secure interactive auth/key handling
                launch_in_terminal "SSH: ${user}@${host}" ssh -p "$port" "${user}@${host}"
                ;;
            "Nmap Scanner")
                gui_require_cmd nmap nmap || continue
                local preset="" target=""
                preset="$(gui_menu "Nmap Scanner" "Scan Type" \
                    "Quick Scan (-T4 -F)" \
                    "Service & OS Detection (-v -sV -O)" \
                    "Full Port Scan (-p- -T4)" \
                    "Host Discovery (-sn)")" || continue
                target="$(gui_entry "Nmap Scanner" "Target IP, CIDR, or Domain:")" || continue
                if ! validate_host_or_ip "$target"; then
                    gui_error "Invalid Input" "Enter a valid IP, CIDR, or domain."
                    continue
                fi
                case "$preset" in
                    "Quick Scan (-T4 -F)")
                        launch_in_terminal "Nmap Quick: ${target}" nmap -T4 -F -- "$target" ;;
                    "Service & OS Detection (-v -sV -O)")
                        launch_in_terminal "Nmap OS/Service: ${target}" sudo nmap -v -sV -O -- "$target" ;;
                    "Full Port Scan (-p- -T4)")
                        launch_in_terminal "Nmap Full: ${target}" nmap -p- -T4 -- "$target" ;;
                    "Host Discovery (-sn)")
                        launch_in_terminal "Nmap Discovery: ${target}" nmap -sn -- "$target" ;;
                esac
                ;;
            "Parrot AnonSurf Status")
                if ! has_cmd anonsurf; then
                    gui_error "AnonSurf Not Installed" "Parrot OS 'anonsurf' is not installed.\n\nInstall with: sudo apt install anonsurf"
                else
                    anonsurf status 2>&1 | gui_text_info "Parrot AnonSurf Status" 640 420
                fi
                ;;
        esac
    done
}
