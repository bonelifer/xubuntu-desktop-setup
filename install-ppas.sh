#!/usr/bin/bash
#
# Script: install-ppas.sh
# Description: Optional module (install-main.sh --with-ppas). Adds the PPAs
#              listed in packages.conf (PPAS), installs the packages that
#              only those PPAs provide (PPA_PACKAGES), then upgrades, so
#              packages already installed from Ubuntu move to the newer
#              PPA builds (LibreOffice, Git, CherryTree, Kid3, Picard,
#              GRUB Customizer).
#
# The core install uses only Ubuntu and official vendor repos; nothing
# outside this module adds a PPA.
#
# Usage: ./install-ppas.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"
# shellcheck source=packages.conf
source "$SCRIPT_DIR/packages.conf"

require_not_root
require_cmd sudo add-apt-repository apt-get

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

    log "PPA packages installed."
}

main "$@"
