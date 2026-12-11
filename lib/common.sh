#!/usr/bin/bash
# Shared helpers for xubuntu-desktop-setup scripts. Source this near the top of a
# script after setting SCRIPT_DIR, e.g.:
#   SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
#   source "$SCRIPT_DIR/lib/common.sh"

log() {
    printf '%s\n' "$*"
}

log_error() {
    printf 'Error: %s\n' "$*" >&2
}

die() {
    log_error "$*"
    exit 1
}

require_root() {
    if [ "$EUID" -ne 0 ]; then
        die "This script must be run as root (use sudo)."
    fi
}

require_not_root() {
    if [ "$EUID" -eq 0 ]; then
        die "This script should not be run as root."
    fi
}

require_cmd() {
    for cmd in "$@"; do
        if ! command -v "$cmd" &>/dev/null; then
            die "Required command not found: $cmd"
        fi
    done
}

# Stops the script unless it runs on Ubuntu 26.04 (Xubuntu reports
# ID=ubuntu), the only release the install-*.sh scripts support. Point
# releases such as 26.04.1 keep VERSION_ID=26.04.
require_ubuntu_2604() {
    local id="" version_id=""
    if [ -r /etc/os-release ]; then
        id="$(. /etc/os-release && echo "${ID:-}")"
        version_id="$(. /etc/os-release && echo "${VERSION_ID:-}")"
    fi
    if [ "$id" != "ubuntu" ] || [ "$version_id" != "26.04" ]; then
        die "This script supports Ubuntu/Xubuntu 26.04 only (found: ${id:-unknown} ${version_id:-unknown})."
    fi
}

# Prints the distro release codename (e.g. "resolute"), or "unknown"
# if lsb_release is unavailable.
detect_codename() {
    if command -v lsb_release &>/dev/null; then
        lsb_release -cs
    else
        echo "unknown"
    fi
}

print_usage_and_exit() {
    local usage="$1"
    log "Usage: $usage"
    exit 1
}
