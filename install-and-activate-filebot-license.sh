#!/usr/bin/bash
#
# Script: install-and-activate-filebot-license.sh
# Description: Activates FileBot license using the provided license file.
#
# Example:
#   ./install-and-activate-filebot-license.sh
#
# Notes:
#   - This script activates a FileBot license using the provided license file.
#   - The license file should be located in a folder named "files" in the same directory as this script.
#

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"
require_ubuntu_2604

# Paths
LICENSE_FILE="$SCRIPT_DIR/files/FileBot_License_PX44657928.psm"

# Check if the license file exists
if [ ! -f "$LICENSE_FILE" ]; then
  echo "Error: License file not found: $LICENSE_FILE"
  exit 1
fi

# FileBot is not in Ubuntu: add its official apt repo. The .sources file
# (DEB822, signing key embedded) is the one FileBot's own deb installer uses.
FILEBOT_SOURCES_URL="https://raw.githubusercontent.com/filebot/plugins/master/apt/filebot.sources"
sudo curl -fsSL --max-time 30 -o /etc/apt/sources.list.d/filebot.sources "$FILEBOT_SOURCES_URL"
sudo chmod 0644 /etc/apt/sources.list.d/filebot.sources
sudo apt-get update

# Install filebot. Its dependencies are installed explicitly, as FileBot's
# installer does, so apt-get autoremove does not remove them later.
sudo apt-get install -y --install-recommends default-jre openjfx zenity mediainfo libchromaprint-tools 7zip unrar
sudo apt install -y --install-suggests --install-recommends filebot

# Activate FileBot license
filebot --license "$LICENSE_FILE"

echo "FileBot license activated successfully."

