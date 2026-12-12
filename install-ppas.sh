#!/usr/bin/bash
#
# Script: install-ppas.sh
# Description: Optional module (install-main.sh --with-ppas). Adds the PPAs
#              listed in packages.conf (PPAS), installs the packages that
#              only those PPAs provide (PPA_PACKAGES), then upgrades, so
#              packages already installed from Ubuntu move to the newer
#              PPA builds (LibreOffice, Git, CherryTree, Kid3, Picard).
#              Also installs Gotify Tray with pipx, since it is published
#              only on PyPI.
#
# The core install uses only Ubuntu and official vendor repos. The only
# other module that adds a PPA is the optional install-chromium.sh.
#
# Usage: ./install-ppas.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"
require_ubuntu_2604
# shellcheck source=packages.conf
source "$SCRIPT_DIR/packages.conf"

require_not_root
require_cmd sudo add-apt-repository apt-get

# Install or upgrade Gotify Tray (PyPI only) for the current user. pipx
# gives it its own virtualenv; Ubuntu blocks system-wide pip installs.
install_gotify_tray() {
    log "Installing Gotify Tray with pipx..."
    sudo apt-get install -y pipx
    if pipx list --short 2>/dev/null | grep -q '^gotify-tray '; then
        pipx upgrade gotify-tray
    else
        pipx install gotify-tray
    fi
    # Adds ~/.local/bin to PATH in the shell profile if it is missing.
    pipx ensurepath
}

# Add every PPA without refreshing after each one; one update follows.
add_ppas() {
    local ppa
    for ppa in "${PPAS[@]}"; do
        log "Adding $ppa..."
        sudo add-apt-repository -y -n "$ppa"
    done
}

main() {
    add_ppas

    log "Refreshing package lists..."
    sudo apt-get update

    log "Installing PPA-only packages..."
    sudo apt-get install -y "${PPA_PACKAGES[@]}"

    log "Upgrading installed packages to their PPA builds..."
    sudo apt-get -y full-upgrade

    install_gotify_tray

    log "PPA packages installed."
}

main "$@"
