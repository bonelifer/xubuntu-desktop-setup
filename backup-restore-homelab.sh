#!/usr/bin/bash
#
# Script: backup-restore-homelab.sh
# Description: Backup and restore ~/homelab, which holds the Docker Compose
# projects and their data. Databases that containers are using cannot be
# copied safely as plain files, so SQLite databases are saved with SQLite's
# own backup command. Files you remove stay in the backup.
#
# Usage: ./backup-restore-homelab.sh [-b|--backup|-r|--restore]
#
# Dependencies: rsync; sqlite3 for backup
#
# Notes:
#   - The backup can contain secrets, such as Dockhand's encryption key, so
#     only the current user can open its folder.
#   - Restore stops if a container from ~/homelab is running, because
#     replacing a database in use can corrupt it. It does not start containers.
#

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"

homelab_dir="$HOME/homelab"
backup_dir="$SCRIPT_DIR/backup/homelab"

status=0

# Lists files with database names under a folder, separated by NUL.
# Arguments: <folder>
list_databases() {
    find "$1" -type f \( -name '*.db' -o -name '*.sqlite' -o -name '*.sqlite3' \) -print0
}

is_sqlite() {
    [ "$(head -c 15 -- "$1" | tr -d '\0')" = "SQLite format 3" ]
}

# Saves one database to the same relative path in the backup. The old backup
# is replaced only after the new copy is complete.
# Arguments: <database file>
backup_database() {
    local source_file="$1"
    local target_file="$backup_dir/${source_file#"$homelab_dir"/}"
    local target_folder temporary
    target_folder="$(dirname "$target_file")"
    mkdir -p "$target_folder" || return 1

    if ! is_sqlite "$source_file"; then
        cp -p -- "$source_file" "$target_file"
        return
    fi

    # Working inside the target folder keeps special characters in the path
    # out of the sqlite3 command.
    temporary="$(cd "$target_folder" && mktemp .homelab-XXXXXX)" || return 1
    if (cd "$target_folder" && sqlite3 -cmd '.timeout 10000' "$source_file" ".backup $temporary") &&
        chmod --reference="$source_file" "$target_folder/$temporary" &&
        mv -f -- "$target_folder/$temporary" "$target_file"; then
        return 0
    fi
    rm -f -- "$target_folder/$temporary"
    return 1
}

backup_homelab() {
    local database

    if [ ! -d "$homelab_dir" ]; then
        log "Path not found, skipping: $homelab_dir"
        return
    fi
    require_cmd rsync sqlite3
    mkdir -p "$backup_dir"

    # Everything except databases and SQLite's side files.
    if ! rsync -a --exclude='*.db' --exclude='*.sqlite' --exclude='*.sqlite3' \
        --exclude='*-wal' --exclude='*-shm' --exclude='*-journal' \
        "$homelab_dir/" "$backup_dir/"; then
        log_error "Failed to back up some files in: $homelab_dir"
        status=1
    fi
    # rsync copies the open permissions of ~/homelab itself; close them again.
    chmod 700 "$backup_dir"

    while IFS= read -r -d '' database; do
        if backup_database "$database"; then
            log "Database backed up: $database"
        else
            log_error "Failed to back up database: $database"
            status=1
        fi
    done < <(list_databases "$homelab_dir")

    [ "$status" -eq 0 ] && log "Homelab backed up to: $backup_dir"
}

# Prints the names of running containers started from ~/homelab. Fails when
# Docker is installed but cannot be asked.
running_homelab_containers() {
    local format='{{.Names}}|{{.Label "com.docker.compose.project.working_dir"}}'
    local containers
    command -v docker >/dev/null 2>&1 || return 0
    # A new install may not have applied the docker group yet, so try sudo too.
    containers="$(docker ps --format "$format" 2>/dev/null || sudo docker ps --format "$format")" || return 1
    awk -F'|' -v folder="$homelab_dir/" 'index($2 "/", folder) == 1 { print $1 }' <<<"$containers"
}

restore_homelab() {
    local database target running folder_mode

    if [ ! -d "$backup_dir" ]; then
        log "No backup found for: $homelab_dir, skipping."
        return
    fi
    require_cmd rsync
    running="$(running_homelab_containers)" || die "Could not ask Docker which containers are running. Nothing was restored."
    if [ -n "$running" ]; then
        die "Stop these containers first, then run the restore again: ${running//$'\n'/ }"
    fi

    mkdir -p "$homelab_dir"
    folder_mode="$(stat -c '%a' "$homelab_dir")"
    # Side files left by the database being replaced would corrupt the
    # restored one.
    while IFS= read -r -d '' database; do
        target="$homelab_dir/${database#"$backup_dir"/}"
        rm -f -- "$target-wal" "$target-shm" "$target-journal"
    done < <(list_databases "$backup_dir")

    if rsync -a "$backup_dir/" "$homelab_dir/"; then
        log "Restored directory: $homelab_dir"
    else
        log_error "Failed to restore directory: $homelab_dir"
        status=1
    fi
    # The backup folder is private; ~/homelab keeps its own permissions.
    chmod "$folder_mode" "$homelab_dir"
}

case "${1:-}" in
    -b|--backup)
        backup_homelab
        ;;
    -r|--restore)
        restore_homelab
        ;;
    *)
        log "Usage: $0 {-b|--backup|-r|--restore}"
        exit 1
        ;;
esac

exit "$status"
