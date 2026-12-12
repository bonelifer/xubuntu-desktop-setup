#!/usr/bin/bash

# Script: install-webapp-manager.sh
# Description: Installs Web App Manager, which runs websites as if they
#              were apps, from Linux Mint's APT repository. Ubuntu does not
#              package it. Pins the repository so that nothing else in it
#              can be installed or replace an Ubuntu package.
# Usage: ./install-webapp-manager.sh
# Ubuntu: 26.04 (Resolute)
# Reference: https://github.com/linuxmint/webapp-manager

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"
require_ubuntu_2604

require_not_root
require_cmd sudo wget dpkg gpg apt-get

# "Linux Mint Repository Signing Key <root@linuxmint.com>"
MINT_FINGERPRINT="302F0738F465C1535761F965A6616109451BBBF2"
MINT_KEY_URL="https://keyserver.ubuntu.com/pks/lookup?op=get&options=mr&search=0x$MINT_FINGERPRINT"
MINT_KEY="/etc/apt/keyrings/linuxmint.asc"
MINT_REPO="/etc/apt/sources.list.d/linuxmint-webapp-manager.sources"
MINT_PREF="/etc/apt/preferences.d/linuxmint-webapp-manager"

# Download and verify Linux Mint's repository signing key.
add_mint_key() {
    log "Installing the Linux Mint repository signing key..."

    local tmp_key
    tmp_key="$(mktemp)"

    # Clear the trap after it runs, or it fires again when main() returns,
    # where tmp_key is unset and set -u aborts the script.
    trap 'rm -f "$tmp_key"; trap - RETURN' RETURN

    if ! wget -q --timeout=30 --tries=3 "$MINT_KEY_URL" -O "$tmp_key"; then
        log_error "Could not download the Linux Mint signing key."
        return 1
    fi

    # Every primary key in the file must be the expected one, since apt
    # trusts all of them.
    local fingerprints
    fingerprints="$(
        gpg --show-keys --with-colons "$tmp_key" 2>/dev/null |
        awk -F: '$1 == "pub" { primary = 1 }
                 $1 == "fpr" && primary { print $10; primary = 0 }'
    )"

    if [[ "$fingerprints" != "$MINT_FINGERPRINT" ]]; then
        log_error "Linux Mint signing key fingerprint verification failed!"
        return 1
    fi

    sudo install -d -m 0755 /etc/apt/keyrings
    sudo install -m 0644 "$tmp_key" "$MINT_KEY"

    log "Linux Mint signing key verified."
}

# Allow only Web App Manager from Mint's repository.
pin_webapp_manager() {
    log "Configuring Web App Manager APT package priorities..."

    sudo tee "$MINT_PREF" >/dev/null <<'EOF'
# Allow only Web App Manager from Linux Mint's repository, so that Mint's
# builds never replace Ubuntu packages.
Package: *
Pin: origin packages.linuxmint.com
Pin-Priority: -1

Package: webapp-manager
Pin: origin packages.linuxmint.com
Pin-Priority: 700
EOF

    sudo chmod 0644 "$MINT_PREF"
}

# Configure Mint's repository using DEB822 format. The server has no HTTPS;
# apt checks the packages against the signing key instead.
add_mint_repository() {
    log "Adding the Linux Mint repository..."

    sudo tee "$MINT_REPO" >/dev/null <<EOF
Types: deb
URIs: http://packages.linuxmint.com
Suites: adrien
Components: main
Architectures: $(dpkg --print-architecture)
Signed-By: $MINT_KEY
EOF

    sudo chmod 0644 "$MINT_REPO"
}

# Update package lists and install Web App Manager.
install_webapp_manager() {
    log "Updating APT package lists..."
    sudo apt-get update

    log "Installing Web App Manager..."
    sudo apt-get install -y webapp-manager
}

main() {
    log "Setting up Web App Manager from the Linux Mint repository..."

    add_mint_key
    # Pin first, so nothing else from Mint is ever a candidate.
    pin_webapp_manager
    add_mint_repository
    install_webapp_manager

    log "Web App Manager has been installed."
}

main "$@"
