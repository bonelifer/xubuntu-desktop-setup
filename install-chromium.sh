#!/usr/bin/bash

# Script: install-chromium.sh
# Description: Optional module (install-main.sh --with-chromium). Installs
#              Chromium as a native DEB from the xtradeb PPA, because
#              Ubuntu's chromium-browser package only installs the Snap.
#              Allows nothing but Chromium from that PPA, blocks Ubuntu's
#              Snap package, and removes the Chromium Snap if present.
# Usage: ./install-chromium.sh
# Ubuntu: 26.04 (Resolute)
# Reference: https://launchpad.net/~xtradeb/+archive/ubuntu/apps

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"
require_ubuntu_2604

require_not_root
require_cmd sudo wget dpkg gpg apt-get

# Signing key of the PPA, as listed on its Launchpad page.
XTRADEB_FINGERPRINT="5301FA4FD93244FBC6F6149982BB6851C64F6880"
XTRADEB_KEY_URL="https://keyserver.ubuntu.com/pks/lookup?op=get&options=mr&search=0x$XTRADEB_FINGERPRINT"
XTRADEB_KEY="/etc/apt/keyrings/xtradeb-apps.asc"
XTRADEB_REPO="/etc/apt/sources.list.d/xtradeb-apps.sources"
XTRADEB_PREF="/etc/apt/preferences.d/xtradeb-apps"

# Download and verify the PPA's signing key.
add_xtradeb_key() {
    log "Installing the xtradeb PPA signing key..."

    local tmp_key
    tmp_key="$(mktemp)"

    # Clear the trap after it runs, or it fires again when main() returns,
    # where tmp_key is unset and set -u aborts the script.
    trap 'rm -f "$tmp_key"; trap - RETURN' RETURN

    if ! wget -q --timeout=30 --tries=3 "$XTRADEB_KEY_URL" -O "$tmp_key"; then
        log_error "Could not download the xtradeb signing key."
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

    if [[ "$fingerprints" != "$XTRADEB_FINGERPRINT" ]]; then
        log_error "xtradeb signing key fingerprint verification failed!"
        return 1
    fi

    sudo install -d -m 0755 /etc/apt/keyrings
    sudo install -m 0644 "$tmp_key" "$XTRADEB_KEY"

    log "xtradeb signing key verified."
}

# Allow only Chromium from the PPA, which also carries Firefox, KeePassXC,
# Calibre and others that would replace the versions installed elsewhere.
# Also keep Ubuntu's Snap package from being installed.
pin_chromium_packages() {
    log "Configuring Chromium APT package priorities..."

    sudo tee "$XTRADEB_PREF" >/dev/null <<'EOF'
Package: *
Pin: release o=LP-PPA-xtradeb-apps
Pin-Priority: -1

Package: chromium chromium-common chromium-driver chromium-l10n chromium-sandbox
Pin: release o=LP-PPA-xtradeb-apps
Pin-Priority: 700

Package: chromium-browser
Pin: release o=Ubuntu
Pin-Priority: -1
EOF

    sudo chmod 0644 "$XTRADEB_PREF"
}

# Configure the PPA using DEB822 format.
add_xtradeb_repository() {
    log "Adding the xtradeb PPA..."

    sudo tee "$XTRADEB_REPO" >/dev/null <<EOF
Types: deb
URIs: https://ppa.launchpadcontent.net/xtradeb/apps/ubuntu
Suites: resolute
Components: main
Architectures: $(dpkg --print-architecture)
Signed-By: $XTRADEB_KEY
EOF

    sudo chmod 0644 "$XTRADEB_REPO"
}

# Update package lists and install the native Chromium package.
install_chromium() {
    log "Updating APT package lists..."
    sudo apt-get update

    local candidate
    candidate="$(LC_ALL=C apt-cache policy chromium | awk '/Candidate:/ {print $2}')"

    if [[ -z "$candidate" || "$candidate" == "(none)" ]]; then
        log_error "The Chromium package is not available from the xtradeb PPA."
        return 1
    fi

    log "Installing Chromium $candidate..."
    sudo apt-get install -y chromium chromium-sandbox
}

# Remove the Chromium Snap only after the DEB installation succeeds. snapd
# keeps a snapshot of its data, including the browser profile, for a while.
remove_chromium_snap() {
    if command -v snap >/dev/null 2>&1 &&
       snap list chromium >/dev/null 2>&1; then
        log "Removing the Chromium Snap..."
        sudo snap remove chromium
    else
        log "The Chromium Snap is not installed."
    fi
}

main() {
    log "Setting up Chromium from the xtradeb PPA..."

    add_xtradeb_key
    # Pin first, so nothing else from the PPA is ever a candidate.
    pin_chromium_packages
    add_xtradeb_repository
    install_chromium
    remove_chromium_snap

    log "Chromium has been installed from the xtradeb PPA."
}

main "$@"
