#!/usr/bin/bash

#
# Script: install-zulu-jdk.sh
# Description: Install Zulu JDK on Ubuntu.
#

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"
require_ubuntu_2604

require_cmd curl gpg sudo

KEY_URL="https://repos.azul.com/azul-repo.key"
KEY_FINGERPRINT="27BC0C8CB3D81623F59BDADCB1998361219BD9C9"
KEYRING="/etc/apt/keyrings/azul.gpg"
REPO_FILE="/etc/apt/sources.list.d/zulu-openjdk.sources"

# Azul's zulu-repo package adds the repository but not its signing key, so
# apt update then fails. Install the key and the repository here instead.
temp_dir="$(mktemp -d)"
trap 'rm -rf -- "$temp_dir"' EXIT

log "Installing Azul's signing key..."
curl -fsSL --connect-timeout 15 --max-time 60 --retry 3 \
    -o "$temp_dir/azul.key" "$KEY_URL"
fingerprint="$(
    gpg --batch --show-keys --with-colons "$temp_dir/azul.key" 2>/dev/null |
        awk -F: '$1 == "fpr" && !found { print $10; found = 1 }'
)"
if [ "$fingerprint" != "$KEY_FINGERPRINT" ]; then
    die "Azul signing key fingerprint verification failed."
fi
gpg --batch --yes --dearmor -o "$temp_dir/azul.gpg" "$temp_dir/azul.key"
sudo install -d -m 0755 /etc/apt/keyrings
sudo install -m 0644 "$temp_dir/azul.gpg" "$KEYRING"

log "Adding Azul's apt repository..."
# Remove the unsigned source that the zulu-repo package writes.
sudo rm -f /etc/apt/sources.list.d/zulu-openjdk.list
sudo tee "$REPO_FILE" >/dev/null <<EOF
Types: deb
URIs: https://repos.azul.com/zulu/deb/
Suites: stable
Components: main
Architectures: $(dpkg --print-architecture)
Signed-By: $KEYRING
EOF
sudo chmod 0644 "$REPO_FILE"

# Install Zulu JDK 25 (current LTS)
sudo apt update
sudo apt install -y zulu25-jdk

# Set Zulu as the default Java interpreter. /usr/lib/jvm/zulu25 is a symlink,
# and update-alternatives only accepts the real path the package registered.
sudo update-alternatives --set java "$(readlink -f /usr/lib/jvm/zulu25/bin/java)"
