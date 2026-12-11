#!/usr/bin/bash

# Script: install-firefox.sh
# Description: Switches Firefox from Ubuntu Snap to Mozilla's official
#              APT repository, removes the Snap, pins Mozilla packages,
#              and restores the Firefox profile.
# Ubuntu: 26.04+ (Resolute and newer)
# Reference: https://support.mozilla.org/en-US/kb/install-firefox-linux

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"
require_ubuntu_2604

require_cmd wget dpkg gpg apt-get

MOZILLA_KEY_URL="https://packages.mozilla.org/apt/repo-signing-key.gpg"
MOZILLA_KEY="/etc/apt/keyrings/packages.mozilla.org.asc"
MOZILLA_REPO="/etc/apt/sources.list.d/mozilla.sources"
MOZILLA_PREF="/etc/apt/preferences.d/mozilla"

MOZILLA_FINGERPRINT="35BAA0B33E9EB396F59CA838C0BA5CE6DC6315A3"

# Download and verify Mozilla's repository signing key.
add_mozilla_repo_key() {
    log "Installing Mozilla repository signing key..."

    local tmp_key
    tmp_key="$(mktemp)"

    # Clear the trap after it runs, or it fires again when main() returns,
    # where tmp_key is unset and set -u aborts the script.
    trap 'rm -f "$tmp_key"; trap - RETURN' RETURN

    wget -q "$MOZILLA_KEY_URL" -O "$tmp_key"

    local fingerprint
    fingerprint="$(
        gpg --show-keys --with-colons "$tmp_key" 2>/dev/null |
        awk -F: '$1 == "fpr" { print $10; exit }'
    )"

    if [[ "$fingerprint" != "$MOZILLA_FINGERPRINT" ]]; then
        log_error "Mozilla signing key fingerprint verification failed!"
        return 1
    fi

    sudo install -d -m 0755 /etc/apt/keyrings
    sudo install -m 0644 "$tmp_key" "$MOZILLA_KEY"

    log "Mozilla signing key verified."
}

# Configure Mozilla's repository using DEB822 format.
add_mozilla_repository() {
    log "Adding Mozilla APT repository..."

    # Remove the old-format source if migrating from an earlier script.
    sudo rm -f /etc/apt/sources.list.d/mozilla.list

    sudo tee "$MOZILLA_REPO" >/dev/null <<EOF
Types: deb
URIs: https://packages.mozilla.org/apt
Suites: mozilla
Components: main
Signed-By: $MOZILLA_KEY
EOF

    sudo chmod 0644 "$MOZILLA_REPO"
}

# Prioritize Mozilla Firefox and prevent Ubuntu's Snap stub
# from being selected during installation or future upgrades.
pin_mozilla_packages() {
    log "Configuring Mozilla APT package priorities..."

    sudo tee "$MOZILLA_PREF" >/dev/null <<'EOF'
Package: *
Pin: origin packages.mozilla.org
Pin-Priority: 1000

Package: firefox
Pin: release o=Ubuntu
Pin-Priority: -1
EOF

    sudo chmod 0644 "$MOZILLA_PREF"
}

# Update package lists and install Mozilla's native DEB package.
install_firefox() {
    log "Updating APT package lists..."

    sudo apt-get update

    log "Checking Mozilla Firefox package availability..."

    local candidate
    candidate="$(apt-cache policy firefox | awk '/Candidate:/ {print $2}')"

    if [[ -z "$candidate" || "$candidate" == "(none)" ]]; then
        log_error "Mozilla Firefox package is not available."
        return 1
    fi

    log "Installing Mozilla Firefox DEB package..."

    sudo apt-get install -y --allow-downgrades firefox

    # Verify that Firefox is installed.
    if ! dpkg -s firefox 2>/dev/null | grep -q '^Status: install ok installed$'; then
        log_error "Firefox installation failed."
        return 1
    fi
}

# Remove Ubuntu's Firefox Snap only after the DEB installation succeeds.
remove_snap_package() {
    if command -v snap >/dev/null 2>&1 &&
       snap list firefox >/dev/null 2>&1; then

        log "Removing Ubuntu Firefox Snap..."

        sudo snap remove firefox
    else
        log "Firefox Snap is not installed."
    fi
}

# Use files/pngegg.png as Firefox's icon by overriding its desktop entry
# under ~/.local/share/applications.
set_firefox_icon() {
    local icon_dir="$HOME/bin/logo"
    local icon_dest="$icon_dir/pngegg.png"
    local icon_src="$SCRIPT_DIR/files/pngegg.png"

    mkdir -p "$HOME/bin" "$icon_dir"

    if [[ ! -f "$icon_src" ]]; then
        log_error "Icon source not found: $icon_src, skipping icon setup."
        return
    fi

    cp "$icon_src" "$icon_dest"

    local desktop_dir="$HOME/.local/share/applications"
    local desktop_file="$desktop_dir/firefox.desktop"

    mkdir -p "$desktop_dir"

    if [[ -f /usr/share/applications/firefox.desktop ]]; then
        cp /usr/share/applications/firefox.desktop "$desktop_file"
    elif [[ ! -f "$desktop_file" ]]; then
        cat <<EOF > "$desktop_file"
[Desktop Entry]
Name=Firefox
Comment=Web Browser
Exec=firefox %u
Terminal=false
Type=Application
Categories=Network;WebBrowser;
EOF
    fi

    if grep -q '^Icon=' "$desktop_file"; then
        sed -i "s|^Icon=.*|Icon=$icon_dest|" "$desktop_file"
    else
        echo "Icon=$icon_dest" >> "$desktop_file"
    fi

    if command -v update-desktop-database >/dev/null 2>&1; then
        update-desktop-database "$desktop_dir"
    fi

    log "Firefox icon set to $icon_dest"
}

# Main installation.
main() {
    log "Setting up Mozilla Firefox from its official APT repository..."

    add_mozilla_repo_key
    add_mozilla_repository
    pin_mozilla_packages
    install_firefox
    remove_snap_package

    log "Firefox has been successfully installed from Mozilla's APT repository."

    set_firefox_icon

    # Restore Firefox profile (via the generic config manager).
    # backup-restore-firefox.sh was folded into backup-restore-configs_paths.sh.
    #
    # bash "$SCRIPT_DIR/backup-restore-configs-manager.sh" -r
}

main "$@"

