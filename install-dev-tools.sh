#!/usr/bin/bash
#
# Script: install-dev-tools.sh
# Description: Installs the development tools that do not come from apt:
#              - Codex CLI (npm, system-wide)
#              - Playwright and its Chromium build (npm, system-wide;
#                the browser goes in ~/.cache/ms-playwright)
#              - marm-memory MCP server (pipx, current user)
#              Tools that are already installed are left as they are.
#              The apt development tools are in packages.conf
#              (DEV_PACKAGES).
#
# Usage: ./install-dev-tools.sh

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"
require_ubuntu_2604

require_not_root
require_cmd sudo

# NodeSource's nodejs package includes npm. install-main.sh only adds that
# repository, so nodejs may still need installing or upgrading from it.
if ! command -v npm &>/dev/null; then
    log "Installing Node.js and npm..."
    sudo apt-get install -y nodejs
fi
if ! command -v pipx &>/dev/null; then
    log "Installing pipx..."
    sudo apt-get install -y pipx
fi
require_cmd npm pipx

# Install an npm package system-wide unless its command already exists.
# Arguments: <command> <npm package>
install_npm_tool() {
    local command_name="$1" package="$2"
    if command -v "$command_name" &>/dev/null; then
        log "$command_name is already installed."
    else
        log "Installing $package..."
        sudo npm install -g "$package"
    fi
}

install_npm_tool codex @openai/codex
install_npm_tool playwright playwright

# Does nothing when this Playwright version's browser is already present.
log "Installing Playwright's Chromium..."
playwright install chromium

if pipx list --short 2>/dev/null | grep -q '^marm-mcp-server '; then
    log "marm-mcp-server is already installed."
else
    log "Installing marm-mcp-server with pipx..."
    pipx install marm-mcp-server
fi
# Adds ~/.local/bin to PATH in the shell profile if it is missing.
pipx ensurepath

log "Development tools installed. Run 'codex login' to sign in to Codex."
