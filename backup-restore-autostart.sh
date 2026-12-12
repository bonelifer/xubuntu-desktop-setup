#!/usr/bin/bash
#
# Script: backup-restore-autostart.sh
# Description: Backs up user and system autostart entries, and restores the
#              user ones.
#
# System entries (/etc/xdg/autostart) are backup-only: they belong to installed
# packages, so restoring them could overwrite a newer release's files. They are
# kept for reference.
#
# Only files directly in each directory are copied, because the desktop ignores
# subdirectories there.
#
# Usage:
#   - To backup autostart configurations:
#       ./backup-restore-autostart.sh -b|--backup
#   - To restore autostart configurations:
#       ./backup-restore-autostart.sh -r|--restore
#   - Verbose mode (optional):
#       ./backup-restore-autostart.sh -v|--verbose
#

set -uo pipefail

# Define paths
script_name=$(basename "$0")
backup_dir="$(dirname "$0")/backup/autostart"

# Function to display usage
usage() {
  echo "Usage: $script_name [-b|--backup|-r|--restore] [-v|--verbose]"
  echo "  -b, --backup   Backup autostart configurations"
  echo "  -r, --restore  Restore the user's autostart configurations"
  echo "  -v, --verbose  Verbose mode (optional)"
  exit 1
}

# Makes a backup directory match the files in an autostart directory, removing
# anything else in the backup.
# Arguments: <autostart directory> <backup directory> [command prefix, e.g. sudo]
mirror_entries() {
  local source_dir="$1" destination_dir="$2"
  shift 2
  "$@" rsync -a --delete --delete-excluded --exclude='*/' "$source_dir/" "$destination_dir/"
}

# Function to backup autostart configurations
backup_autostart() {
  # Create backup directory
  mkdir -p "$backup_dir" || { echo "Error: Failed to create backup directory. Exiting."; exit 1; }

  # Backup autostart entries
  mirror_entries "$HOME/.config/autostart" "$backup_dir/user_autostart" || { echo "Error: Failed to backup autostart configurations."; exit 1; }
  mirror_entries "/etc/xdg/autostart" "$backup_dir/system_autostart" sudo || { echo "Error: Failed to backup system autostart configurations."; exit 1; }
}

# Function to restore the user's autostart configurations
restore_autostart() {
  # Check if backup directory exists
  if [ ! -d "$backup_dir/user_autostart" ]; then
    echo "Error: Backup directory not found: $backup_dir/user_autostart"
    exit 1
  fi

  # Restore autostart entries
  mkdir -p "$HOME/.config/autostart" || { echo "Error: Failed to create $HOME/.config/autostart."; exit 1; }
  rsync -a --exclude='*/' "$backup_dir/user_autostart/" "$HOME/.config/autostart/" || { echo "Error: Failed to restore autostart configurations."; exit 1; }
}

# Check command-line arguments
verbose=false
while [[ "$#" -gt 0 ]]; do
  case "$1" in
    -b|--backup)
      action="backup"
      ;;
    -r|--restore)
      action="restore"
      ;;
    -v|--verbose)
      verbose=true
      ;;
    *)
      usage
      ;;
  esac
  shift
done

# Perform action based on provided arguments
case "$action" in
  backup)
    backup_autostart
    ;;
  restore)
    restore_autostart
    ;;
  *)
    usage
    ;;
esac

# Print verbose message if in verbose mode
if [ "$verbose" = true ]; then
  echo "Operation completed successfully."
fi

