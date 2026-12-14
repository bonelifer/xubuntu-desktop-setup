#!/usr/bin/bash

#
# Script: backup-wifi.sh
# Description: Backup saved WiFi network names and pre-shared keys (PSKs)
# from NetworkManager. Backup only -- not auto-restored; a running system
# already has its own live connection profiles, and unattended restore of
# plaintext keys is not something to automate. The backup file contains
# plaintext passwords, so it's written with 600 permissions.
# Usage:       ./backup-wifi.sh [-b|--backup]
#

set -uo pipefail

# Define paths
script_dir="$(cd "$(dirname "$0")" && pwd)"
backup_dir="$script_dir/backup/wifi"
# Ubuntu keeps Wi-Fi settings in /etc/netplan and writes the connection files
# to /run at boot. Older profiles can still be in /etc.
connections_dirs=(
    "/etc/NetworkManager/system-connections"
    "/run/NetworkManager/system-connections"
)

# Function to backup WiFi network names and PSKs
backup_wifi() {
    local out_file="$backup_dir/wifi_psk_backup.txt"
    local networks
    mkdir -p "$backup_dir" # Create backup directory if not exists

    # Prints "<network>  <key>" per line. Netplan's prefix is removed from
    # the names. A folder that does not exist is skipped.
    networks="$(sudo grep -rHs '^psk=' "${connections_dirs[@]}" \
        | sed -E 's|^[^:]*/(netplan-(NM-[0-9a-f-]{36}-)?)?([^/:]*)\.nmconnection:psk=|\3  |' \
        | sort -u)"
    if [ -z "$networks" ]; then
        echo "Error: No WiFi PSKs found; any earlier backup was kept." >&2
        return 1
    fi
    (umask 077 && printf '%s\n' "$networks" > "$out_file") && chmod 600 "$out_file" || return 1
    echo "WiFi PSKs backed up successfully to $out_file (permissions set to 600 -- contains plaintext passwords)"
}

# Main function
main() {
    # Parsing command-line arguments
    while [[ $# -gt 0 ]]; do
        key="$1"
        case $key in
            -b|--backup)
                backup_wifi || exit 1
                ;;
            *)
                echo "Unknown option: $key"
                exit 1
                ;;
        esac
        shift # past argument or value
    done
}

# Call main function with provided arguments
main "$@"
