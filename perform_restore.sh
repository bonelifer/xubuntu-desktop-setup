#!/usr/bin/bash
#
# Script: perform_restore.sh
# Description: Runs every restore-capable backup-restore-*.sh script in
#              restore mode. Mirrors perform_backup.sh.
#
# Most apps are restored generically via backup-restore-configs-manager.sh,
# driven by the path list in backup-restore-configs_paths.sh -- add a new
# app there instead of writing a new backup-restore-<app>.sh script.
# CherryTree stays standalone because it discovers matching desktop DB files
# at runtime.
# Personal data stays standalone because it uses a separate backup root.
# apply-theme.sh runs after the generic config restore so hand-installed theme
# files are present before the saved theme is applied.
#
# backup-crontab.sh and backup-fstab.sh are deliberately NOT called here --
# both are backup-only by design (see their own headers for why): restoring
# an old crontab or fstab over a live one risks silently reverting changes
# made since the backup, so that's left to manual review instead of an
# automatic restore.
# backup-restore-autostart.sh likewise leaves the system autostart entries alone.
#
# Usage: ./perform_restore.sh
#
# Each step is independent and best-effort: one component being unavailable
# (e.g. no KeePassXC backup found) shouldn't stop the rest of the restore
# from running, so this intentionally does not use `set -e`. The exit status
# is 1 if any step failed, so callers can report it.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

status=0

run_step() {
    if ! "$@"; then
        echo "Warning: '$*' exited with a non-zero status." >&2
        status=1
    fi
}

run_step bash "$SCRIPT_DIR/backup-restore-autostart.sh" --restore
run_step bash "$SCRIPT_DIR/backup-restore-cherrytree.sh" --restore
run_step bash "$SCRIPT_DIR/backup-restore-fonts.sh" --restore
run_step bash "$SCRIPT_DIR/backup-restore-homelab.sh" --restore
run_step bash "$SCRIPT_DIR/backup-restore-keepassxc.sh" --restore
run_step bash "$SCRIPT_DIR/backup-restore-personal-data.sh" --restore
run_step bash "$SCRIPT_DIR/backup-restore-plank.sh" restore
run_step bash "$SCRIPT_DIR/backup-restore-trackpoint_touchpad_sensitivity.sh" --load
run_step bash "$SCRIPT_DIR/backup-restore-configs-manager.sh" --restore
run_step bash "$SCRIPT_DIR/apply-theme.sh"

exit "$status"
