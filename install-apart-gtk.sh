#!/usr/bin/bash

# Script: install-apart-gtk.sh
# Description: Download and install the apart-gtk package from a GitHub release.
#
# Usage: ./install-apart-gtk.sh
#
# Dependencies: curl, jq (for parsing JSON)
#
# Notes:
#   - This script retrieves the latest release of the apart-gtk package from a GitHub repository,
#     downloads the corresponding .deb file, and installs it using apt-get.
#

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"
require_ubuntu_2604

require_cmd curl jq sudo

install_latest_github_deb alexheretic/apart-gtk
