#!/usr/bin/bash

# Script: install-git-credential-manager.sh
# Description: Script to install Git Credential Manager on Linux
# Usage: ./install-git-credential-manager.sh
# Dependencies: curl, jq, wget

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"
require_ubuntu_2604

require_cmd curl jq wget

username="git-ecosystem"
repo_name="git-credential-manager"

# Function to get the latest release's .deb download URL from GitHub
get_latest_release() {
    local architecture
    case "$(dpkg --print-architecture)" in
        amd64) architecture=x64 ;;
        arm64) architecture=arm64 ;;
        *) die "Unsupported architecture for Git Credential Manager" ;;
    esac

    curl -fsSL --max-time 30 \
        "https://api.github.com/repos/$username/$repo_name/releases/latest" |
        jq -er --arg prefix "gcm-linux-$architecture-" '
            [.assets[] |
                select(.name | startswith($prefix) and endswith(".deb")) |
                .browser_download_url]
            | if length == 1 then .[0]
              else error("Expected exactly one matching Git Credential Manager package")
              end
        '
}

# Download the latest Git Credential Manager package from GitHub releases
latest_release="$(get_latest_release)"
temp_file="$(mktemp)"
wget -O "$temp_file" "$latest_release"
log "Downloaded: $latest_release"

# Install the Git Credential Manager package using dpkg
sudo dpkg -i "$temp_file"

# Cleanup temporary file
rm "$temp_file"

# Configure Git Credential Manager
git-credential-manager configure

