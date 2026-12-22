# SimonSec

A modular pentesting, networking, wireless auditing, and system administration toolkit optimized for **Parrot OS** (with full compatibility across Debian-based Linux distributions). Features both a fast interactive **Terminal CLI** and a **Zenity Desktop GUI** sharing a single, clean codebase.

---

## Features

- **Parrot OS Native Support**
  - Auto-detects Parrot OS and uses `parrot-upgrade` for safe rolling upgrades (with `apt full-upgrade` fallback).
  - Auto-detects Parrot OS MATE's `mate-terminal` (plus `x-terminal-emulator`, `xfce4-terminal`, `konsole`, `gnome-terminal`, `qterminal`, `xterm`).
  - Built-in **Parrot AnonSurf** status and Tor routing controls.
  - Supports modern Linux networking (`ip`, `iw`, `mdk4`) with seamless fallbacks (`ifconfig`, `iwconfig`, `mdk3`).
  - Registers a **Parrot OS Applications menu** desktop launcher (`simonsec.desktop`).
- **System & Diagnostics** — OS/Parrot mode, kernel, CPU, GPU, RAM, storage, network/wireless overview, AnonSurf status, and a built-in dependency health check (`simonsec --check`).
- **Networking & Recon** — Local interfaces & routes, Internet TTL bypass (`65`) & restore (`64`) / custom TTL, formatted IP/domain geolocation lookup, secure SSH client (key/interactive or `SSHPASS`-isolated `sshpass`), Nmap scan presets (quick, OS/service, full port, ping sweep, custom), and AnonSurf control.
- **APT / Parrot Package Manager** — `parrot-upgrade` / `full-upgrade`, repository update, multi-package install/remove, package search, and autoremove/autoclean.
- **Wireless Security Toolkit** — Auto-detected wireless adapter picker (showing mode & channel), monitor mode enable (`airmon-ng check kill` + `start`) & disable (with `NetworkManager` recovery), channel switcher, `airodump-ng` scanning & WPA handshake capture, `aireplay-ng` injection test & targeted deauth, and `mdk4`/`mdk3` beacon flooding.

---

## Terminal Installation (Parrot OS)

Clone the repository and run the terminal installer:

```bash
git clone https://github.com/mikhailsimon/simonsec.git
cd simonsec
chmod +x install.sh
sudo ./install.sh
```

### Installer Options

```bash
sudo ./install.sh                  # Interactive system-wide install (/opt/simonsec -> /usr/local/bin/simonsec)
sudo ./install.sh --yes            # Unattended install with automatic APT dependency installation
./install.sh --local               # User-local install (~/.local/share/simonsec -> ~/.local/bin/simonsec)
./install.sh --local --skip-deps   # User-local install without running apt
sudo ./install.sh --uninstall      # Cleanly remove SimonSec, symlinks, and desktop entry
```

---

## Usage

Once installed, run `simonsec` from any terminal:

```bash
simonsec                 # Launch interactive CLI main menu
simonsec --gui           # Launch Zenity graphical interface (or run: simonsec-gui)
simonsec --check         # Verify Parrot OS environment and required tools
simonsec --help          # Show all CLI flags and shortcuts
```

### Direct Module Shortcuts

Jump straight into any module without navigating menus:

```bash
simonsec diag            # System & Parrot OS diagnostics
simonsec net             # Networking, TTL, IP lookup, SSH, Nmap, AnonSurf
simonsec apt             # Parrot OS / APT package manager
simonsec wifi            # Wireless auditing toolkit
simonsec --gui wifi      # Open Wireless Toolkit in Zenity GUI
```

You can also run directly from the repository without installing (`./bin/simonsec`, `./simonsec_cli.sh`, or `./simonsec`).

---

## Project Structure

```text
simonsec/
├── bin/
│   └── simonsec            # Unified CLI/GUI launcher & subcommand router
├── lib/
│   ├── common.sh           # Colors, Parrot OS detection, validators, wireless/terminal helpers
│   ├── ui_cli.sh           # Interactive terminal menu, prompt & adapter picker framework
│   └── ui_gui.sh           # Zenity dialog & PolicyKit/sudo framework
├── modules/
│   ├── diagnostics.sh      # System, hardware, network, AnonSurf & dependency checks
│   ├── networking.sh       # Interfaces, TTL control, IP lookup, SSH, Nmap & AnonSurf
│   ├── apt.sh              # Parrot-upgrade & APT package management
│   └── wireless.sh         # Monitor mode, channel, airodump-ng, aireplay-ng & mdk4/mdk3
├── assets/
│   ├── banner.txt          # ASCII art banner
│   └── simonsec.desktop    # Parrot OS MATE Applications menu entry template
├── tests/
│   └── test_simonsec.sh    # Automated syntax, unit & installer test suite
├── install.sh              # Parrot OS terminal installer & uninstaller
├── simonsec                # Backwards-compatible GUI/auto wrapper
└── simonsec_cli.sh         # Backwards-compatible CLI wrapper
```

---

## Legal Notice

SimonSec is intended strictly for authorized security auditing, network administration, and educational testing on systems and networks you own or have explicit permission to test.
