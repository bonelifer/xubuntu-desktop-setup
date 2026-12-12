#!/usr/bin/bash
#
# Script: install-angryipscanner.sh
# Description: Downloads and installs the latest Angry IP Scanner .deb release.
# Reference: https://github.com/angryip/ipscan/releases
#

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"
require_ubuntu_2604

require_cmd curl jq sudo

install_latest_github_deb angryip/ipscan

log "Angry IP Scanner has been installed successfully."
