#!/usr/bin/bash
#
# Script: install-main.sh
# Description:
# Orchestrates the setup of a new Ubuntu/Xubuntu system by:
# 0. Installing curl and rsync, which a fresh install may not have.
# 1. Enabling universe/multiverse and the third-party vendor repos (no PPAs;
#    those are added only by the optional --with-ppas and --with-chromium
#    modules).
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
# A package, repository or module that fails does not stop the install: it is
# recorded, the rest continues, and the failures are listed at the end. Only
# problems that would break every later step stop it early: the wrong Ubuntu
# release, no sudo, curl or rsync missing, or an apt/dpkg state that cannot be
# repaired. An empty package list in packages.conf is skipped.
#
# The output of each run is saved to logs/install-<date>_<time>.log.
#
# Usage:
#   ./install-main.sh [--with-<optional-module> ...] [--list] [-h|--help]
#
# Run --list to see available optional modules.
#
# Exit: 0 if everything succeeded, 1 if anything failed, 130 if interrupted.

# No `set -e`: lib/install-steps.sh checks each step and continues after a
# failure.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh" || exit 1
# shellcheck source=lib/install-steps.sh
source "$SCRIPT_DIR/lib/install-steps.sh" || exit 1
# shellcheck source=lib/run-log.sh
source "$SCRIPT_DIR/lib/run-log.sh" || exit 1
# shellcheck source=packages.conf
source "$SCRIPT_DIR/packages.conf" || exit 1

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

# From here on, everything printed is also saved to logs/install-<date>.log.
record_run_log install "$SCRIPT_DIR/install-main.sh" "$@"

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
    local key_file="$STEP_STATE_DIR/${name}.key"
    # Download first, so a failed download keeps a key from an earlier run.
    curl -fsSL --max-time 60 -o "$key_file" "$key_url"
    sudo mkdir -p /etc/apt/keyrings
    sudo gpg --dearmor --yes -o "$keyring" "$key_file"
    add_apt_source "$name" "${deb_line/signed-by:/signed-by=$keyring}"
    # Fails if apt cannot use the repository; run_step then disables it.
    sudo apt-get update
}

install_prerequisites() {
    log "Installing curl and rsync..."
    # Neither is guaranteed on Ubuntu 26.04: no Xubuntu/Ubuntu metapackage
    # depends on curl, and rsync is only a Recommends of ubuntu-standard.
    # curl is needed below for repo signing keys; rsync by the backup and
    # restore scripts.
    run_step "apt package list update" sudo apt-get update
    sudo apt-get install -y curl rsync ||
        stop_install "Could not install curl and rsync, which later steps need."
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

    run_step "apt repository: yarn" add_keyed_repo yarn https://dl.yarnpkg.com/debian/pubkey.gpg \
        "deb [signed-by:] https://dl.yarnpkg.com/debian/ stable main"

    run_step "apt repository: onedrive" add_keyed_repo onedrive https://download.opensuse.org/repositories/home:/npreining:/debian-ubuntu-onedrive/xUbuntu_26.04/Release.key \
        "deb [signed-by:] https://download.opensuse.org/repositories/home:/npreining:/debian-ubuntu-onedrive/xUbuntu_26.04/ ./"

    run_step "apt repository: systray-x" add_keyed_repo systray-x https://download.opensuse.org/repositories/home:/Ximi1970:/Mozilla:/Add-ons/xUbuntu_26.04/Release.key \
        "deb [signed-by:] https://download.opensuse.org/repositories/home:/Ximi1970:/Mozilla:/Add-ons/xUbuntu_26.04 ./"

    # Key file name from Spotify's Linux download page; it changes when
    # Spotify rotates the key.
    run_step "apt repository: spotify" add_keyed_repo spotify https://download.spotify.com/debian/pubkey_5384CE82BA52C83A.asc \
        "deb [signed-by:] https://repository.spotify.com stable non-free"
}

install_msfonts() {
    echo "ttf-mscorefonts-installer msttcorefonts/accepted-mscorefonts-eula select true" | sudo debconf-set-selections
    sudo apt-get install -y ttf-mscorefonts-installer
}

add_nodesource_repo() {
    curl -fsSL https://deb.nodesource.com/setup_current.x | sudo -E bash -
}

install_core_packages() {
    log "Refreshing package list and performing full upgrade..."
    run_step "apt package list update" sudo apt update
    run_step "system upgrade (apt full-upgrade)" sudo apt -y full-upgrade

    install_apt_packages "core packages" "${APT_PACKAGES[@]}"

    install_apt_packages "PHP packages" "${PHP_PACKAGES[@]}"
    if dpkg -s php8.5-fpm &>/dev/null; then
        run_step "restart of php8.5-fpm" sudo systemctl restart php8.5-fpm.service
    fi

    install_apt_packages "development tools" "${DEV_PACKAGES[@]}"

    install_apt_packages "DVD integration" libdvd-pkg libdvdread8t64
    if dpkg -s libdvd-pkg &>/dev/null; then
        run_step "DVD codec setup (libdvd-pkg)" sudo dpkg-reconfigure libdvd-pkg
    fi

    log "Accepting ttf-mscorefonts-installer EULA and installing..."
    run_step "apt package: ttf-mscorefonts-installer" install_msfonts

    log "Installing topgrade via Cargo..."
    run_step "topgrade (cargo)" cargo install --locked --version 17.17.0 topgrade
    export PATH="$PATH:$HOME/.cargo/bin"

    log "Installing Node.js via NodeSource..."
    run_step "apt repository: NodeSource (Node.js)" add_nodesource_repo

    local -a purge_packages=("${APT_PURGE_PACKAGES[@]}")
    if [ "${#purge_packages[@]}" -gt 0 ]; then
        log "Purging unwanted packages..."
        run_step "removal of unwanted packages" sudo apt purge -y "${purge_packages[@]}"
    else
        log "No packages to purge listed, skipping."
    fi
}

install_snaps() {
    # Copied so that a list deleted from packages.conf counts as empty.
    local -a snaps=("${SNAP_PACKAGES[@]}") classic_snaps=("${SNAP_CLASSIC_PACKAGES[@]}")
    local entry name channel flags
    if [ $((${#snaps[@]} + ${#classic_snaps[@]})) -eq 0 ]; then
        log "No snap packages listed, skipping."
        return
    fi
    if ! command -v snap &>/dev/null; then
        record_failure "all snap packages (the snap command is missing)"
        return
    fi

    log "Installing snap packages..."
    run_step "snap refresh" sudo snap refresh
    for name in "${snaps[@]}"; do
        run_step "snap: $name" sudo snap install "$name"
    done
    for entry in "${classic_snaps[@]}"; do
        IFS=':' read -r name channel flags <<<"$entry"
        # shellcheck disable=SC2086
        run_step "snap: $name" sudo snap install "$name" ${channel:+--channel="$channel"} $flags
    done
}

# Installs the Flatpaks listed in packages.conf, system-wide.
install_listed_flatpaks() {
    local -a flatpaks=("${FLATPAK_PACKAGES[@]}")
    local entry remote app
    if [ "${#flatpaks[@]}" -eq 0 ]; then
        log "No flatpak packages listed, skipping."
        return
    fi

    log "Installing flatpak packages..."
    run_step "Flathub setup (system-wide)" \
        flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
    for entry in "${flatpaks[@]}"; do
        IFS=':' read -r remote app <<<"$entry"
        run_step "flatpak: $app" flatpak install -y "$remote" "$app"
    done
}

install_keepassxc() {
    flatpak remote-add --user --if-not-exists flathub \
        https://dl.flathub.org/repo/flathub.flatpakrepo
    flatpak install --user -y flathub org.keepassxc.KeePassXC
}

install_flatpaks() {
    if ! command -v flatpak &>/dev/null; then
        record_failure "all flatpak packages, including KeePassXC (the flatpak command is missing)"
        return
    fi
    install_listed_flatpaks
    log "Installing KeePassXC..."
    run_step "flatpak: org.keepassxc.KeePassXC (--user)" install_keepassxc
}

run_core_modules() {
    log "Running core install modules..."
    local module
    for module in "${CORE_MODULES[@]}"; do
        local module_path="$SCRIPT_DIR/$module"
        if [ -f "$module_path" ]; then
            log "--- $module ---"
            run_step "module: $module" bash "$module_path"
        else
            record_failure "module: $module (file not found)"
        fi
    done
}

run_optional_modules() {
    local key
    for key in "${with_modules[@]}"; do
        # restore runs last, in run_restore_if_requested.
        [ "$key" = "restore" ] && continue
        local module="${OPTIONAL_MODULES[$key]}"
        local module_path="$SCRIPT_DIR/$module"
        log "--- optional: $module ---"
        run_step "module: $module" bash "$module_path"
    done
}

# Restore user data only when --with-restore was given. Runs after every
# install step, so packages installed later cannot overwrite restored
# configs. A failed install step does not prevent the restore.
run_restore_if_requested() {
    local key
    for key in "${with_modules[@]}"; do
        if [ "$key" = "restore" ]; then
            log "--- optional: ${OPTIONAL_MODULES[restore]} ---"
            run_step "module: ${OPTIONAL_MODULES[restore]}" \
                bash "$SCRIPT_DIR/${OPTIONAL_MODULES[restore]}"
            return
        fi
    done
}

main() {
    sudo true || die "This script needs sudo access."
    init_install_steps

    install_prerequisites
    run_step "universe/multiverse components" enable_base_repos
    add_third_party_repos
    install_core_packages
    install_snaps
    install_flatpaks
    run_core_modules
    run_optional_modules
    run_restore_if_requested

    if command -v thunar &>/dev/null && [ -n "${DISPLAY:-}" ]; then
        # Keep it open when the log recording ends and closes its terminal:
        # ignore the hangup signal, then move it to its own session.
        trap '' HUP
        setsid thunar "$SCRIPT_DIR/notes" </dev/null &>/dev/null &
    fi

    print_failure_summary || exit 1
    log "install-main.sh complete."
}

main
