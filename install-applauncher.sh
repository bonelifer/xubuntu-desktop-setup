#!/usr/bin/bash
#
# Script: install-applauncher.sh
# Description: Installs AppImageLauncher (including the ail-cli tool that
#              install-drill-search.sh uses) from the .deb attached to the
#              latest GitHub release of TheAssassin/AppImageLauncher.
#              Its PPA (appimagelauncher-team/stable) has no Ubuntu 26.04
#              build, so the release .deb is used instead.
#
# Usage: ./install-applauncher.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"
require_ubuntu_2604

require_cmd curl jq dpkg sudo

RELEASE_API="https://api.github.com/repos/TheAssassin/AppImageLauncher/releases/latest"

main() {
    local arch
    arch="$(dpkg --print-architecture)"

    log "Looking up the latest AppImageLauncher release..."
    local release_json
    release_json="$(curl -fsSL --max-time 30 "$RELEASE_API")"

    # Release assets are named appimagelauncher_<version>_<arch>.deb.
    local download_url
    download_url="$(jq -r --arg suffix "_${arch}.deb" \
        '[.assets[] | select(.name | endswith($suffix)) | .browser_download_url][0] // empty' \
        <<<"$release_json")"
    if [[ -z "$download_url" ]]; then
        die "No AppImageLauncher .deb for $arch in the latest release."
    fi

    # Not local: the EXIT trap runs after main returns.
    temp_dir="$(mktemp -d)"
    # Let apt's unprivileged _apt user read the .deb.
    chmod 755 "$temp_dir"
    trap 'rm -rf "$temp_dir"' EXIT

    local deb_file="$temp_dir/${download_url##*/}"
    log "Downloading ${download_url##*/}..."
    curl -fsSL --max-time 300 -o "$deb_file" "$download_url"

    # apt-get resolves the package's dependencies, unlike dpkg -i.
    sudo apt-get install -y "$deb_file"

    if ! command -v ail-cli >/dev/null 2>&1; then
        die "AppImageLauncher installed, but ail-cli is not on PATH."
    fi
    log "AppImageLauncher installed."
}

main "$@"
