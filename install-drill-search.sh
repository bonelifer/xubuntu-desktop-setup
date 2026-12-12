#!/usr/bin/bash
#
# Script: install-drill-search.sh
# Description: Installs and integrates the Drill Search AppImage with
# AppImageLauncher, from the "apps" folder next to this script. The AppImage
# is not part of the repo, so the step is skipped when the file is missing.
# It is also skipped when Drill is already in ~/Applications, where
# AppImageLauncher keeps integrated AppImages and the backup restores them.
#

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"
require_ubuntu_2604

# Define the path to the AppImage file
appimage_file="$SCRIPT_DIR/apps/Drill-1.0.0-GTK.AppImage"

# AppImageLauncher adds an underscore and a hash to the file name
if compgen -G "$HOME/Applications/Drill-1.0.0-GTK*.AppImage" >/dev/null; then
    log "Drill Search is already installed."
    exit 0
fi

# Skip this step if there is nothing to install
if [ ! -f "$appimage_file" ]; then
    log "AppImage file not found at $appimage_file; skipping Drill Search."
    exit 0
fi

# Make the AppImage file executable
chmod +x "$appimage_file"

# Integrate the AppImage with AppImageLauncher
if ail-cli integrate "$appimage_file"; then
    echo "AppImage $appimage_file installed and integrated successfully"
else
    echo "Error: Failed to install and integrate AppImage $appimage_file"
    exit 1
fi

