#!/usr/bin/bash

# Script: backup-restore-keepassxc.sh
# Description: Backup and Restore the last active KeePassXC database, with a desktop fallback.
#
# Usage: ./backup-restore-keepassxc.sh [-b|--backup|-r|--restore]
#
# Dependencies: basename, cmp, cp, grep
#
# Notes:
#   - KeePassXC does not need to be running for backup or restore.
#   - Restore keeps a desktop database that differs from the backup as <name>.kdbx.~N~.
#   - It checks Flatpak, Snap, state, cache, and config locations for the last active database.
#   - If no valid last active database is found, it uses all desktop .kdbx files.
#   - The backup directory is created within the directory where the script is located.
#   - Ensure that the required dependencies are installed and accessible in your environment.
#

set -uo pipefail

# Function to log messages
log_message() {
    local message="$1"
    echo "$(date +"%Y-%m-%d %T") - $message"
}

# Define backup directory
script_dir="$(cd "$(dirname "$0")" && pwd)"
backup_dir="$script_dir/backup/keepassxc"

# Create backup directory if it doesn't exist
mkdir -p "$backup_dir"

# Copies one database to the desktop. An existing file with other contents is
# kept as <name>.~N~, since it may be newer than the backup.
# Arguments: <database file>
restore_database() {
    local source_file="$1"
    local target_file
    target_file="$HOME/Desktop/$(basename "$source_file")"
    if cmp -s -- "$source_file" "$target_file"; then
        log_message "Already up to date: $target_file"
        return 0
    fi
    if ! cp --backup=numbered -- "$source_file" "$target_file"; then
        log_message "Failed to restore: $target_file"
        return 1
    fi
    log_message "Restored: $target_file"
}

shopt -s nullglob
config_files=(
    # KeePassXC 2.8 and later
    "$HOME/.var/app/org.keepassxc.KeePassXC/.local/state/keepassxc/keepassxc.ini"
    "$HOME/.local/state/keepassxc/keepassxc.ini"
    # Earlier versions
    "$HOME/.var/app/org.keepassxc.KeePassXC/cache/keepassxc/keepassxc.ini"
    "$HOME/snap/keepassxc/current/.cache/keepassxc/keepassxc.ini"
    "$HOME/.cache/keepassxc/keepassxc.ini"
    "$HOME/.config/keepassxc/keepassxc.ini"
)
last_db_path=""

for config_file in "${config_files[@]}"; do
    if [ -f "$config_file" ]; then
        last_db_path=$(grep -m 1 '^LastActiveDatabase=' "$config_file" || true)
        last_db_path=${last_db_path#LastActiveDatabase=}
        if [ -n "$last_db_path" ]; then
            log_message "KeePassXC configuration file found: $config_file"
            break
        fi
    fi
done

case "${1:-}" in
    -b | --backup)
        if [ -n "$last_db_path" ] && [ -f "$last_db_path" ]; then
            database_files=("$last_db_path")
        else
            database_files=("$HOME/Desktop/"*.kdbx)
        fi
        if [ "${#database_files[@]}" -eq 0 ]; then
            log_message "No KeePassXC databases found in: $HOME/Desktop/"
            exit 1
        fi
        if ! cp -- "${database_files[@]}" "$backup_dir/"; then
            log_message "Failed to copy the KeePassXC databases to: $backup_dir/"
            exit 1
        fi
        log_message "KeePassXC databases copied to: $backup_dir/"
        ;;
    -r | --restore)
        if [ -n "$last_db_path" ] && [ -f "$backup_dir/$(basename "$last_db_path")" ]; then
            database_files=("$backup_dir/$(basename "$last_db_path")")
        else
            database_files=("$backup_dir/"*.kdbx)
        fi
        if [ "${#database_files[@]}" -eq 0 ]; then
            log_message "No KeePassXC databases found in: $backup_dir/"
            exit 1
        fi
        mkdir -p "$HOME/Desktop"
        restore_status=0
        for database_file in "${database_files[@]}"; do
            restore_database "$database_file" || restore_status=1
        done
        exit "$restore_status"
        ;;
    *)
        log_message "Invalid argument. Usage: $0 [-b|--backup|-r|--restore]"
        exit 1
        ;;
esac
