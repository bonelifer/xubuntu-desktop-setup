#!/usr/bin/bash
#
# Script: install-add-sudoers-no-password.sh
# Description: Add current user to sudoers for password-less sudo
# Purpose: This script adds the current user to the sudoers list to allow password-less sudo
# Usage: Run it as the user who should get password-less sudo, with or without
#   sudo in front; it asks for sudo itself when needed.
#
# References:
#   - https://askubuntu.com/questions/334318/sudoers-file-enable-nopasswd-for-user-all-commands
#   - https://linuxtect.com/how-to-run-sudo-command-without-password-with-nopasswd/

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"
require_ubuntu_2604

# install-main.sh runs modules as the normal user, so get root here if needed.
if [ "$EUID" -ne 0 ]; then
    exec sudo bash "$SCRIPT_DIR/$(basename "${BASH_SOURCE[0]}")"
fi

# Under sudo, $USER is root; SUDO_USER is the user who ran sudo.
target_user="${SUDO_USER:-}"
if [ -z "$target_user" ] || [ "$target_user" = "root" ]; then
    die "Run this from your own account, not from a root login."
fi
if ! [[ "$target_user" =~ ^[A-Za-z_][A-Za-z0-9_.-]*$ ]] || ! id -- "$target_user" &>/dev/null; then
    die "Cannot add this user to sudoers: $target_user"
fi

# The last matching sudoers rule wins, and /etc/sudoers.d is read in
# alphabetical order after the %sudo rule in /etc/sudoers. "zz-" puts this file
# last. File names containing a "." are ignored, so replace any in the user name.
sudoers_dir="/etc/sudoers.d"
sudoers_file="$sudoers_dir/zz-nopasswd-${target_user//./_}"

# Check the rule before it goes live: a broken sudoers file can disable sudo.
# The "." in the temporary name keeps sudo from reading it.
temp_file="$(mktemp "$sudoers_dir/.nopasswd.XXXXXX")"
trap 'rm -f -- "$temp_file"' EXIT
printf '%s ALL=(ALL:ALL) NOPASSWD: ALL\n' "$target_user" >"$temp_file"
chmod 0440 "$temp_file"
visudo -c -f "$temp_file" >/dev/null || die "The new sudoers rule is not valid; nothing was changed."
mv -f -- "$temp_file" "$sudoers_file"

# Remove the files earlier versions of this script created.
rm -f -- "$sudoers_dir/dont-prompt-root-for-sudo-password" \
    "$sudoers_dir/dont-prompt-$target_user-for-sudo-password"

# -k ignores a remembered password, so this only passes if the rule is in effect.
if ! runuser -u "$target_user" -- sudo -k -n true; then
    die "$sudoers_file was installed, but sudo still asks $target_user for a password. Check for a later rule in /etc/sudoers."
fi
log "$target_user can now use sudo without a password ($sudoers_file)."
