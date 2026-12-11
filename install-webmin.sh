#!/usr/bin/bash

# Script: install-webmin.sh
# Description: Install Webmin on Ubuntu Linux via the official installer
# script, which configures Webmin's own apt repo/key and installs it.
# This is the sole owner of the Webmin repo/key setup; install-main.sh does
# not duplicate it.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"
require_ubuntu_2604

temp_dir="$(mktemp -d)"
trap 'rm -rf "$temp_dir"' EXIT

cd "$temp_dir"
curl -fsSL -O https://software.virtualmin.com/gpl/scripts/install.sh
chmod +x ./install.sh
sudo ./install.sh
