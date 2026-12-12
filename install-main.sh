#!/usr/bin/bash
#
# Script: install-main.sh
# Description:
# Orchestrates the setup of a new Ubuntu/Xubuntu system by:
# 0. Installing curl and rsync, which a fresh install may not have.
# 1. Enabling universe/multiverse and the third-party vendor repos (no PPAs;
#    those are added only by the optional --with-ppas module).
# 2. Refreshing package lists and performing a full upgrade.
# 3. Installing the core package set (packages.conf), PHP, DVD codecs, fonts,
#    topgrade, and Node.js.
# 4. Installing Snap and Flatpak packages (packages.conf).
# 5. Running each core install-*.sh module (packages.conf: CORE_MODULES).
# 6. Optionally running hardware-specific/security-sensitive modules when
#    explicitly requested with --with-<name> (packages.conf: OPTIONAL_MODULES).
# 7. With --with-restore only, restoring user data (perform_restore.sh) as
#    the very last step, after everything is installed. No other install
#    script restores user data.
#
# Usage:
#   ./install-main.sh [--with-<optional-module> ...] [--list] [-h|--help]
#
# Run --list to see available optional modules.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"
# shellcheck source=packages.conf
source "$SCRIPT_DIR/packages.conf"

usage() {
    cat <<EOF
Usage: $(basename "$0") [--with-<optional-module> ...] [--list] [-h|--help]

Optional modules (skipped unless requested):
$(for key in "${!OPTIONAL_MODULES[@]}"; do echo "  --with-$key  (${OPTIONAL_MODULES[$key]})"; done | sort)
EOF
}

with_modules=()
for arg in "$@"; do
    case "$arg" in
        -h|--help)
            usage
            exit 0
            ;;
        --list)
            usage
            exit 0
            ;;
        --with-*)
            key="${arg#--with-}"
            if [ -z "${OPTIONAL_MODULES[$key]+set}" ]; then
                die "Unknown optional module: $key (see --list)"
            fi
            with_modules+=("$key")
            ;;
        *)
            die "Unknown argument: $arg (see --help)"
            ;;
    esac
done

require_ubuntu_2604
require_not_root
require_cmd sudo wget

add_apt_source() {
    # add_apt_source <list-name> <deb-line...>
    local list_name="$1"
    shift
    printf '%s\n' "$@" | sudo tee "/etc/apt/sources.list.d/${list_name}.list" >/dev/null
}

add_keyed_repo() {
    # add_keyed_repo <name> <key-url> <deb-line>
    local name="$1" key_url="$2" deb_line="$3"
    local keyring="/etc/apt/keyrings/${name}.gpg"
    sudo mkdir -p /etc/apt/keyrings
    curl -fsSL "$key_url" | sudo gpg --dearmor --yes -o "$keyring"
    add_apt_source "$name" "${deb_line/signed-by:/signed-by=$keyring}"
}

install_prerequisites() {
    log "Installing curl and rsync..."
    # Neither is guaranteed on Ubuntu 26.04: no Xubuntu/Ubuntu metapackage
    # depends on curl, and rsync is only a Recommends of ubuntu-standard.
    # curl is needed below for repo signing keys; rsync by the backup and
    # restore scripts.
    sudo apt-get update
    sudo apt-get install -y curl rsync
}

enable_base_repos() {
    log "Enabling universe/multiverse components..."
    # Ubuntu 26.04 keeps its archive in DEB822 format in
    # /etc/apt/sources.list.d/ubuntu.sources, so the components are enabled
    # there instead of in a separate .list file that would duplicate it.
    # add-apt-repository edits ubuntu.sources and is a no-op when a
    # component is already enabled. The Canonical partner repo is gone.
    sudo add-apt-repository -y -n universe
    sudo add-apt-repository -y -n multiverse
    # Remove the .list file earlier versions of this script wrote.
    sudo rm -f /etc/apt/sources.list.d/ubuntu-extra-components.list
}

add_third_party_repos() {
    log "Adding third-party keyed repositories..."
    # Note: WineHQ and Webmin repos are intentionally NOT added here.
    # install-winehq.sh and install-webmin.sh (both CORE_MODULES) own those
    # repos end-to-end so there is exactly one place each is configured.

    add_keyed_repo yarn https://dl.yarnpkg.com/debian/pubkey.gpg \
        "deb [signed-by:] https://dl.yarnpkg.com/debian/ stable main"

    add_keyed_repo onedrive https://download.opensuse.org/repositories/home:/npreining:/debian-ubuntu-onedrive/xUbuntu_26.04/Release.key \
        "deb [signed-by:] https://download.opensuse.org/repositories/home:/npreining:/debian-ubuntu-onedrive/xUbuntu_26.04/ ./"

    add_keyed_repo systray-x https://download.opensuse.org/repositories/home:/Ximi1970:/Mozilla:/Add-ons/xUbuntu_26.04/Release.key \
        "deb [signed-by:] https://download.opensuse.org/repositories/home:/Ximi1970:/Mozilla:/Add-ons/xUbuntu_26.04 ./"

    # Key file name from Spotify's Linux download page; it changes when
    # Spotify rotates the key.
    add_keyed_repo spotify https://download.spotify.com/debian/pubkey_5384CE82BA52C83A.asc \
        "deb [signed-by:] https://repository.spotify.com stable non-free"
}

install_core_packages() {
    log "Refreshing package list and performing full upgrade..."
    sudo apt update && sudo apt -y full-upgrade

    log "Installing core packages..."
    sudo apt install -y --install-recommends "${APT_PACKAGES[@]}"

    log "Installing PHP 8.5..."
    sudo apt install -y "${PHP_PACKAGES[@]}"
    sudo systemctl restart php8.5-fpm.service

    log "Installing development tools..."
    sudo apt install -y "${DEV_PACKAGES[@]}"

    log "Installing DVD integration..."
    sudo apt install -y libdvd-pkg libdvdread8t64
    sudo dpkg-reconfigure libdvd-pkg

    log "Accepting ttf-mscorefonts-installer EULA and installing..."
    echo "ttf-mscorefonts-installer msttcorefonts/accepted-mscorefonts-eula select true" | sudo debconf-set-selections
    sudo apt-get install -y ttf-mscorefonts-installer

    log "Installing topgrade via Cargo..."
    cargo install --locked --version 17.17.0 topgrade
    export PATH="$PATH:$HOME/.cargo/bin"

    log "Installing Node.js via NodeSource..."
    curl -fsSL https://deb.nodesource.com/setup_current.x | sudo -E bash -

    log "Purging unwanted packages..."
    sudo apt purge -y "${APT_PURGE_PACKAGES[@]}"
}

install_snaps() {
    log "Installing snap packages..."
    sudo snap refresh
    sudo snap install "${SNAP_PACKAGES[@]}"
    for entry in "${SNAP_CLASSIC_PACKAGES[@]}"; do
        IFS=':' read -r name channel flags <<<"$entry"
        # shellcheck disable=SC2086
        sudo snap install "$name" ${channel:+--channel="$channel"} $flags
    done
}

install_flatpaks() {
    log "Installing flatpak packages..."
    flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
    for entry in "${FLATPAK_PACKAGES[@]}"; do
        IFS=':' read -r remote app <<<"$entry"
        flatpak install -y "$remote" "$app"
    done
    flatpak remote-add --user --if-not-exists flathub \
        https://dl.flathub.org/repo/flathub.flatpakrepo
    flatpak install --user -y flathub org.keepassxc.KeePassXC
}

run_core_modules() {
    log "Running core install modules..."
    for module in "${CORE_MODULES[@]}"; do
        local module_path="$SCRIPT_DIR/$module"
        if [ -x "$module_path" ] || [ -f "$module_path" ]; then
            log "--- $module ---"
            bash "$module_path"
        else
            log_error "Module not found, skipping: $module"
        fi
    done
}

run_optional_modules() {
    for key in "${with_modules[@]}"; do
        # restore runs last, in run_restore_if_requested.
        [ "$key" = "restore" ] && continue
        local module="${OPTIONAL_MODULES[$key]}"
        local module_path="$SCRIPT_DIR/$module"
        log "--- optional: $module ---"
        bash "$module_path"
    done
}

# Restore user data only when --with-restore was given. Runs after every
# install step, so packages installed later cannot overwrite restored
# configs.
run_restore_if_requested() {
    local key
    for key in "${with_modules[@]}"; do
        if [ "$key" = "restore" ]; then
            log "--- optional: ${OPTIONAL_MODULES[restore]} ---"
            bash "$SCRIPT_DIR/${OPTIONAL_MODULES[restore]}"
            return
        fi
    done
}

install_grub_customizer() {
    log "Installing GRUB Customizer..."
    sudo apt update
    sudo apt install -y grub-customizer
}

main() {
    install_prerequisites
    enable_base_repos
    add_third_party_repos
    install_core_packages
    install_snaps
    install_flatpaks
    run_core_modules
    run_optional_modules
    install_grub_customizer
    run_restore_if_requested

    if command -v thunar &>/dev/null && [ -n "${DISPLAY:-}" ]; then
        thunar "$SCRIPT_DIR/notes" &
    fi

    log "install-main.sh complete."
}

main
