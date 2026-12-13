#!/usr/bin/bash
#
# Script: install-tweaks.sh
# Description: Installs system tweaks for a ThinkPad laptop running
# Xubuntu 26.04 -- sets nano as the default editor, opens Markdown files in
# Ghostwriter, prepares ConTeXt for PDF export, disables the
# xfce4-screensaver lock, removes Apport, installs and configures TLP, runs
# fstrim hourly, disables touchpads while an external mouse is connected,
# and disables the TrackPoint.
#
# Swap is not changed here: use utilities/swap-partition.sh, run by hand
# with the partition named explicitly.
#
# The tweaks are independent: if one fails, the rest are still applied, and
# the script exits 1 at the end.
#

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"
require_ubuntu_2604

# Reports each command that fails. Without `set -e` the script continues.
status=0
trap 'log_error "Failed: $BASH_COMMAND"; status=1' ERR

# Set Nano as the default editor for crontab. update-alternatives needs the
# path nano registered, which is /bin/nano on Ubuntu.
sudo update-alternatives --set editor /bin/nano

# Open Markdown files in Ghostwriter. Zettlr is also installed and would
# otherwise become the default.
if [ -f /usr/share/applications/org.kde.ghostwriter.desktop ] \
    && command -v xdg-mime >/dev/null 2>&1; then
    xdg-mime default org.kde.ghostwriter.desktop text/markdown text/x-markdown
fi

# Build ConTeXt's file index for this user. Without it, Ghostwriter's
# "PDF (ConTeXt)" export fails with "unknown script 'mtx-context.lua'".
if command -v mtxrun >/dev/null 2>&1; then
    mtxrun --generate >/dev/null
fi

# Disable the screen lock. Xubuntu uses xfce4-screensaver, not GNOME's.
if command -v xfconf-query >/dev/null 2>&1; then
    xfconf-query -c xfce4-screensaver -p /lock/enabled -n -t bool -s false
fi

# Remove false-positive internal errors, then disable and purge Apport.
if [ -f /etc/default/apport ]; then
    sudo sed -i 's/enabled=1/enabled=0/g' /etc/default/apport
fi
if dpkg-query -W -f='${Status}' apport 2>/dev/null | grep -q 'install ok installed'; then
    sudo systemctl disable apport.service
    sudo apt purge -y apport
fi

# Check if laptop, install tlp and powertop. TLP 1.8 reads drop-in files
# from /etc/tlp.d/ (/etc/default/tlp is no longer used). The battery starts
# charging below 75% and stops at 80%, which reduces battery wear on a
# laptop that is mostly plugged in. Suggested packages are skipped: with
# them apt pulls in ~90 more (postfix, redis-server, Ruby, a DKMS module).
if [ -d "/proc/acpi/button/lid" ]; then
    sudo apt install -y tlp powertop
    sudo install -d -m 0755 /etc/tlp.d
    printf '%s\n' "# Managed by xubuntu-desktop-setup install-tweaks.sh" \
        "CPU_BOOST_ON_BAT=0" \
        "START_CHARGE_THRESH_BAT0=75" \
        "STOP_CHARGE_THRESH_BAT0=80" \
        | sudo tee /etc/tlp.d/50-xubuntu-desktop-setup.conf >/dev/null
    sudo systemctl restart tlp
    # Restarting the service does not apply charge thresholds right away;
    # setcharge writes them to the battery now (TLP also sets them at boot).
    sudo tlp setcharge
fi

# Earlier versions of this script edited util-linux's own fstrim unit
# files, which breaks fstrim on 26.04 ("mutually exclusive arguments").
# Reinstall util-linux to restore them if they were modified.
if dpkg --verify util-linux 2>/dev/null | grep -q '/fstrim\.\(timer\|service\)$'; then
    sudo apt-get install --reinstall -y util-linux
fi

# Run fstrim hourly instead of weekly, via a drop-in override so package
# updates neither undo it nor conflict with it. The empty OnCalendar=
# clears the stock weekly schedule first. RandomizedDelaySec=0 drops the
# stock timer's random delay of up to 100 minutes, and AccuracySec=1min
# replaces its 1h accuracy window, so each run starts on the hour.
sudo install -d -m 0755 /etc/systemd/system/fstrim.timer.d
printf '%s\n' "[Timer]" "OnCalendar=" "OnCalendar=hourly" "RandomizedDelaySec=0" \
    "AccuracySec=1min" \
    | sudo tee /etc/systemd/system/fstrim.timer.d/hourly.conf >/dev/null
sudo systemctl daemon-reload
sudo systemctl restart fstrim.timer

# Disable each touchpad while an external mouse is connected. Touchpads are
# found by the libinput tapping property, which only touchpads have (their
# names vary, e.g. "Synaptics TM3471-020"). xfsettingsd applies libinput
# properties stored per device in the xfconf "pointers" channel, keyed by
# the device name with "/" removed and spaces turned into "_".
# "Send Events Mode Enabled" = 0,1 means disabled-on-external-mouse.
if command -v xinput >/dev/null 2>&1 && command -v xfconf-query >/dev/null 2>&1; then
    for id in $(xinput list --id-only 2>/dev/null); do
        # Floating devices are listed with a "∼" marker; skip non-IDs.
        case "$id" in ''|*[!0-9]*) continue ;; esac
        if ! xinput list-props "$id" 2>/dev/null | grep -q 'libinput Tapping Enabled ('; then
            continue
        fi
        touchpad="$(xinput list --name-only "$id")"
        key="$(printf '%s' "$touchpad" | sed 's|/||g; s/ /_/g')"
        xfconf-query -c pointers -p "/$key/Properties/libinput_Send_Events_Mode_Enabled" \
            -n -a -t int -s 0 -t int -s 1
    done
fi

# Disable the TrackPoint with a udev rule that tells libinput to ignore
# every input device with "TrackPoint" in its name. It works below X/XFCE
# (also on Wayland) for all users, and takes effect at the next login or
# reboot.
printf '%s\n' \
    "# Managed by xubuntu-desktop-setup install-tweaks.sh: libinput ignores the TrackPoint." \
    'ACTION=="add|change", KERNEL=="event*", ATTRS{name}=="*TrackPoint*", ENV{LIBINPUT_IGNORE_DEVICE}="1"' \
    | sudo tee /etc/udev/rules.d/90-disable-trackpoint.rules >/dev/null
sudo udevadm control --reload
sudo udevadm trigger --action=change --subsystem-match=input

# Additional tweaks for ThinkPad
# Configure TrackPoint sensitivity (adjust values as needed)
#xinput --set-prop "TPPS/2 IBM TrackPoint" "libinput Accel Speed" 0.5

# Configure touchpad sensitivity (adjust values as needed)
#xinput --set-prop "SynPS/2 Synaptics TouchPad" "libinput Accel Speed" 0.5

exit "$status"
