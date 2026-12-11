#!/usr/bin/bash
#
# Script: utilities/swap-partition.sh
# Description: Manual utility (not run by install-main.sh). Sets up a swap
#              partition that you name explicitly: formats it as swap if it
#              is not swap already, adds it to /etc/fstab by UUID, and turns
#              it on. Optionally removes the swap file Ubuntu creates
#              (/swap.img) and sets vm.swappiness persistently.
#
# Usage:
#   utilities/swap-partition.sh [options] DEVICE
#
# Options:
#   -r, --remove-swapfile   After the partition is active, turn off and delete
#                           the swap file(s) listed in /etc/fstab (/swap.img)
#                           and comment out their fstab lines
#   -s, --swappiness N      Set vm.swappiness to N (0-200) now and at boot,
#                           via /etc/sysctl.d/99-swappiness.conf
#   -y, --yes               Do not ask before formatting a partition that
#                           already holds a filesystem
#   -n, --dry-run           Show what would be done; change nothing
#   -h, --help              Show this help
#
# Example:
#   utilities/swap-partition.sh --remove-swapfile --swappiness 100 /dev/nvme0n1p3
#
# Safety: refuses anything that is not a partition, or that is mounted.
# Formatting a partition that holds a filesystem erases it, so that asks
# for the device name to be typed back unless --yes is given. /etc/fstab is
# backed up before it is changed.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/../lib/common.sh"

device=""
remove_swapfile=false
swappiness=""
assume_yes=false
dry_run=false
fstab_backed_up=false

usage() {
    sed -n '3,30p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

parse_args() {
    if [ "$#" -eq 0 ]; then
        usage
        exit 0
    fi
    while [ "$#" -gt 0 ]; do
        case "$1" in
            -r|--remove-swapfile) remove_swapfile=true; shift ;;
            -s|--swappiness)
                [ "$#" -ge 2 ] || die "$1 needs a value from 0 to 200"
                swappiness="$2"
                shift 2
                ;;
            -y|--yes) assume_yes=true; shift ;;
            -n|--dry-run) dry_run=true; shift ;;
            -h|--help) usage; exit 0 ;;
            -*) die "Unknown option: $1 (see --help)" ;;
            *)
                [ -z "$device" ] || die "Only one device can be given."
                device="$1"
                shift
                ;;
        esac
    done
    [ -n "$device" ] || die "No device given (see --help)."
    if [ -n "$swappiness" ]; then
        if ! [[ "$swappiness" =~ ^[0-9]+$ ]] || [ "$swappiness" -gt 200 ]; then
            die "--swappiness must be a whole number from 0 to 200, got: $swappiness"
        fi
    fi
}

# Run a command, or only print it in dry-run mode.
run() {
    if $dry_run; then
        printf 'Would run:'
        printf ' %q' "$@"
        printf '\n'
    else
        "$@"
    fi
}

backup_fstab() {
    $fstab_backed_up && return
    local backup
    backup="/etc/fstab.$(date +%Y%m%d-%H%M%S).bak"
    log "Backing up /etc/fstab to $backup..."
    run sudo cp -p /etc/fstab "$backup"
    fstab_backed_up=true
}

# Check the device is an unmounted partition, and format it as swap if it
# is not swap already.
prepare_partition() {
    [ -b "$device" ] || die "$device is not a block device."

    local type fstype mounts
    type="$(lsblk -dno TYPE "$device")"
    fstype="$(lsblk -dno FSTYPE "$device")"
    mounts="$(lsblk -dno MOUNTPOINTS "$device")"

    [ "$type" = "part" ] || die "$device is a $type, not a partition. Give a partition such as /dev/sdX2."
    [ -z "$mounts" ] || die "$device is mounted at $mounts. Unmount it first."

    if [ "$fstype" = "swap" ]; then
        log "$device is already a swap partition; it will not be reformatted."
        return
    fi

    if [ -n "$fstype" ]; then
        log "WARNING: $device holds a $fstype filesystem. Formatting it as swap erases it."
        lsblk -o NAME,SIZE,FSTYPE,LABEL,MODEL "$device"
        if ! $assume_yes && ! $dry_run; then
            local answer
            read -r -p "Type $device to erase it and use it as swap: " answer
            [ "$answer" = "$device" ] || die "Not confirmed; nothing changed."
        fi
    fi

    log "Formatting $device as swap..."
    run sudo mkswap "$device"
}

# Add the partition to /etc/fstab by UUID (unless already there) and turn
# it on.
enable_partition() {
    local uuid
    if $dry_run && [ "$(lsblk -dno FSTYPE "$device")" != "swap" ]; then
        uuid="<new UUID>"
    else
        uuid="$(lsblk -dno UUID "$device")"
        [ -n "$uuid" ] || die "Could not read the UUID of $device."
    fi

    if grep -qE "^[[:space:]]*UUID=${uuid}[[:space:]]" /etc/fstab; then
        log "/etc/fstab already has UUID=$uuid."
    else
        backup_fstab
        log "Adding UUID=$uuid to /etc/fstab as swap..."
        if $dry_run; then
            log "Would append: UUID=$uuid none swap sw 0 0"
        else
            echo "UUID=$uuid none swap sw 0 0" | sudo tee -a /etc/fstab >/dev/null
        fi
    fi

    if swapon --show=NAME --noheadings | grep -qxF "$(readlink -f "$device")"; then
        log "$device is already in use as swap."
    else
        log "Turning on swap on $device..."
        run sudo swapon "$device"
    fi
}

# Turn off and delete swap files listed in fstab, and comment their lines.
remove_swap_files() {
    local files file
    files="$(awk '!/^[[:space:]]*#/ && $3 == "swap" && $1 ~ /^\// && $1 !~ /^\/dev\// { print $1 }' /etc/fstab)"
    if [ -z "$files" ]; then
        log "No swap files listed in /etc/fstab."
        return
    fi
    backup_fstab
    while read -r file; do
        log "Removing swap file $file..."
        if swapon --show=NAME --noheadings | grep -qxF "$file"; then
            run sudo swapoff "$file"
        fi
        run sudo sed -i "s|^\\([[:space:]]*\\)$file\\([[:space:]]\\)|# &|" /etc/fstab
        run sudo rm -f "$file"
    done <<<"$files"
}

set_swappiness() {
    log "Setting vm.swappiness to $swappiness (now and at boot)..."
    if $dry_run; then
        log "Would write: vm.swappiness = $swappiness to /etc/sysctl.d/99-swappiness.conf"
    else
        echo "vm.swappiness = $swappiness" | sudo tee /etc/sysctl.d/99-swappiness.conf >/dev/null
    fi
    run sudo sysctl -w "vm.swappiness=$swappiness"
}

main() {
    parse_args "$@"
    require_not_root
    require_cmd sudo lsblk swapon mkswap awk
    $dry_run && log "Dry run: nothing will be changed."

    prepare_partition
    enable_partition
    if $remove_swapfile; then
        remove_swap_files
    fi
    if [ -n "$swappiness" ]; then
        set_swappiness
    fi

    log "Done. Current swap:"
    swapon --show
}

main "$@"
