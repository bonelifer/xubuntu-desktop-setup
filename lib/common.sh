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

# Installs the .deb for this architecture from a GitHub repo's latest
# release, with its dependencies.
# Arguments: <owner/repo>
install_latest_github_deb() {
    local repo="$1" arch download_url temp_dir status=0
    arch="$(dpkg --print-architecture)"

    # Release assets are named <name>_<version>_<arch>.deb.
    download_url="$(
        curl -fsSL --max-time 30 \
            "https://api.github.com/repos/$repo/releases/latest" |
            jq -r --arg suffix "_${arch}.deb" \
                '[.assets[] | select(.name | endswith($suffix)) | .browser_download_url][0] // empty'
    )" || die "Could not look up the latest release of $repo."
    if [ -z "$download_url" ]; then
        die "No .deb for $arch in the latest release of $repo."
    fi

    temp_dir="$(mktemp -d)"
    # Let apt's unprivileged _apt user read the .deb.
    chmod 755 "$temp_dir"
    log "Downloading ${download_url##*/}..."
    # apt-get resolves the package's dependencies, unlike dpkg -i.
    curl -fsSL --max-time 300 -o "$temp_dir/${download_url##*/}" "$download_url" &&
        sudo apt-get install -y "$temp_dir/${download_url##*/}" || status=$?
    rm -rf -- "$temp_dir"
    return "$status"
}

print_usage_and_exit() {
    local usage="$1"
    log "Usage: $usage"
    exit 1
}
