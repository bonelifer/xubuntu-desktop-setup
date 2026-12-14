#!/usr/bin/bash
#
# Script: utilities/setup-home-wifi.sh
# Description: Manual utility (not run by install-main.sh). Sets up the home
#              Wi-Fi again after a reinstall. Run it while connected to either
#              of the router's two networks, which must be named NAME and
#              NAME-5G and share one password. It:
#                - names each connection after its network,
#                - gives both the static address 192.168.1.80,
#                - adds the second network if it is in range, and prefers
#                  NAME-5G,
#                - removes Wi-Fi settings the installer can leave under a
#                  wired port, which make the netplan file invalid.
#              The password is read from the current connection; nothing about
#              the networks is stored in this script. Other saved networks are
#              not changed. Wi-Fi drops for a few seconds while the script
#              reconnects and tries the second network.
#
#              New settings are checked before they are installed. If the
#              router cannot be reached afterwards, the previous settings are
#              restored. A copy of them stays in /var/backups.
#
# Usage:
#   utilities/setup-home-wifi.sh OPTION
#
# Options:
#   -a, --apply     Set up both networks
#   -n, --dry-run   Show what would change, without changing anything
#   -h, --help      Show this help

set -Eeuo pipefail

readonly STATIC_IP="192.168.1.80"
# Where netplan writes the connection files NetworkManager reads.
readonly CONNECTIONS_DIR="/run/NetworkManager/system-connections"

work_dir=""
backup_dir=""
restore_needed=0
current_uuid=""

usage() {
    cat <<USAGE
Usage: ${0##*/} OPTION

  -a, --apply     Set up both home networks with the address ${STATIC_IP}
  -n, --dry-run   Show what would change, without changing anything
  -h, --help      Show this help
USAGE
}

die() {
    echo "Error: $*" >&2
    exit 1
}

# Makes NetworkManager read its connection files again, and waits until it
# answers.
reload_connections() {
    sudo nmcli connection reload || return 1
    local _
    for _ in {1..15}; do
        nmcli general status >/dev/null 2>&1 && return 0
        sleep 1
    done
    return 1
}

# Connects to a saved connection. Arguments: <uuid>
connect() {
    sudo nmcli --wait 30 connection up uuid "$1" >/dev/null
}

router_answers() {
    ping -c 3 -W 2 "$gateway" >/dev/null 2>&1
}

# Puts the previous settings back if the script stops before the new ones
# are known to work, and removes the working copy, which holds the password.
finish() {
    local status=$?
    trap - EXIT
    if [[ "$restore_needed" == 1 ]]; then
        echo "Restoring the previous network settings..." >&2
        # The connection files are restored as well, because netplan cannot
        # write them again from an invalid file.
        if sudo rsync -a --checksum --delete "$backup_dir/netplan/" /etc/netplan/ &&
            sudo rsync -a --checksum --delete --include='netplan-*' --exclude='*' \
                "$backup_dir/connections/" "$CONNECTIONS_DIR/" &&
            reload_connections && connect "$current_uuid"; then
            echo "Previous settings restored." >&2
        else
            echo "Restore failed. The previous files are in $backup_dir" >&2
        fi
        [[ "$status" != 0 ]] || status=1
    fi
    [[ -z "$work_dir" ]] || sudo rm -rf -- "$work_dir"
    exit "$status"
}

# Reads the connected Wi-Fi network: device, uuid, name, password, addresses.
read_current_network() {
    local current prefix
    device="$(nmcli -t -f DEVICE,TYPE,STATE device |
        awk -F: '$2 == "wifi" && $3 == "connected" && !found { print $1; found = 1 }')"
    [[ -n "$device" ]] || die "no connected Wi-Fi device found."
    current_uuid="$(nmcli -g GENERAL.CON-UUID device show "$device")"
    current_ssid="$(nmcli -e no -g 802-11-wireless.ssid connection show "$current_uuid")"
    key_mgmt="$(nmcli -g 802-11-wireless-security.key-mgmt connection show "$current_uuid")"
    [[ "$key_mgmt" == wpa-psk || "$key_mgmt" == sae ]] ||
        die "'$current_ssid' does not use a normal Wi-Fi password."
    password="$(sudo nmcli -s -e no -g 802-11-wireless-security.psk connection show "$current_uuid")"
    [[ -n "$password" ]] || die "could not read the password of '$current_ssid'."

    current="$(nmcli -g IP4.ADDRESS device show "$device")"
    current="${current%% *}"
    prefix="${current#*/}"
    gateway="$(nmcli -g IP4.GATEWAY device show "$device")"
    # nmcli separates multiple values with " | ".
    dns="$(nmcli -g IP4.DNS device show "$device" | tr -s '| ' ' ')"
    [[ -n "$current" && -n "$gateway" ]] ||
        die "could not read the current address and gateway."
    # Guards against running this on a different network, such as a hotspot.
    [[ "$prefix" == 24 && "${gateway%.*}" == "${STATIC_IP%.*}" ]] ||
        die "'$current_ssid' (gateway $gateway/$prefix) is not the ${STATIC_IP%.*}.0/24 network."
    if [[ "${current%/*}" != "$STATIC_IP" ]] &&
        ping -c 2 -W 1 "$STATIC_IP" >/dev/null 2>&1; then
        die "$STATIC_IP is already in use by another device."
    fi
}

in_range() {
    grep -Fxq -- "$1" <<<"$visible"
}

# Updates the netplan files in a folder. Reads the settings as JSON from
# standard input, so the password never appears in the process list. Prints
# one line per change, and nothing when everything is already right.
# Arguments: <folder>
update_netplan_files() {
    sudo python3 -I -c '
import json, os, sys, uuid
from pathlib import Path
import yaml

folder = Path(sys.argv[1])
want = json.load(sys.stdin)
files = {p: yaml.safe_load(p.read_text()) or {} for p in sorted(folder.glob("*.yaml"))}
changed = set()


def network(path):
    return files[path].get("network") or {}


def is_right(name, device):
    """Whether a saved definition already has the wanted settings."""
    point = device["access-points"][name]
    manager = point.get("networkmanager") or {}
    priority = (manager.get("passthrough") or {}).get("connection.autoconnect-priority", "0")
    return (
        len(device["access-points"]) == 1
        and device.get("addresses") == [want["address"]]
        and not device.get("dhcp4")
        and manager.get("name") == name
        and (point.get("auth") or {}).get("password") == want["password"]
        and (str(priority) == "0") == (name == want["preferred"])
    )


# The installer can copy Wi-Fi settings under a wired port, where netplan
# does not allow them.
for path in files:
    for port, device in (network(path).get("ethernets") or {}).items():
        if device and "access-points" in device:
            del device["access-points"]
            device.pop("networkmanager", None)
            changed.add(path)
            print(f"Remove invalid Wi-Fi settings from wired port {port} in {path.name}")

new_files = {}
for name in want["names"]:
    found = [
        (path, key)
        for path in files
        for key, device in (network(path).get("wifis") or {}).items()
        if name in ((device or {}).get("access-points") or {})
    ]
    if len(found) == 1 and is_right(name, network(found[0][0])["wifis"][found[0][1]]):
        continue

    connection = want["uuid"] if name == want["current"] else None
    for path, key in found:
        wifis = network(path)["wifis"]
        point = wifis[key]["access-points"].pop(name) or {}
        connection = connection or (point.get("networkmanager") or {}).get("uuid")
        if not wifis[key]["access-points"]:
            del wifis[key]
        if not wifis:
            del network(path)["wifis"]
        changed.add(path)
    connection = connection or str(uuid.uuid4())

    route = {"to": "default", "via": want["gateway"]}
    passthrough = {}
    if name != want["preferred"]:
        # A second default route needs its own metric to be valid.
        route["metric"] = 700
        passthrough["connection.autoconnect-priority"] = "-1"
    manager = {"uuid": connection, "name": name}
    device = {
        "renderer": "NetworkManager",
        "match": {},
        "addresses": [want["address"]],
        "routes": [route],
        "dhcp6": True,
        "access-points": {
            name: {
                "auth": {"key-management": want["key_management"], "password": want["password"]},
                "networkmanager": {**manager, "passthrough": passthrough},
            }
        },
        "networkmanager": manager,
    }
    if want["dns"]:
        device["nameservers"] = {"addresses": want["dns"]}
    # The file and device names NetworkManager itself uses with netplan.
    new_files[folder / f"90-NM-{connection}.yaml"] = {
        "network": {"version": 2, "wifis": {f"NM-{connection}": device}}
    }
    address = want["address"]
    print(f"Set up {name} with the address {address}")

for path in changed - set(new_files):
    if path.name.startswith("90-NM-") and not set(network(path)) - {"version", "renderer"}:
        path.unlink()
        continue
    # Keep the comment lines at the top of the file.
    lines = path.read_text().splitlines(keepends=True)
    comments = []
    for line in lines:
        if not line.startswith("#"):
            break
        comments.append(line)
    path.write_text("".join(comments) + yaml.safe_dump(files[path], sort_keys=False))
for path, data in new_files.items():
    path.unlink(missing_ok=True)
    with os.fdopen(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "w") as output:
        yaml.safe_dump(data, output, sort_keys=False)
' "$1"
}

# The settings for update_netplan_files as JSON. Arguments: <network>...
settings_json() {
    PASSWORD="$password" python3 -I -c '
import json, os, sys
current, preferred, uuid, address, gateway, dns, management, *names = sys.argv[1:]
print(json.dumps({
    "current": current, "preferred": preferred, "uuid": uuid, "address": address,
    "gateway": gateway, "dns": dns.split(), "key_management": management,
    "names": names, "password": os.environ["PASSWORD"],
}))' "$current_ssid" "$preferred" "$current_uuid" "$STATIC_IP/24" "$gateway" "$dns" \
        "${key_mgmt#wpa-}" "$@"
}

# Prints the uuid of a saved network. Arguments: <network>
uuid_of() {
    local id
    while IFS= read -r id; do
        if [[ "$(nmcli -e no -g 802-11-wireless.ssid connection show "$id" 2>/dev/null)" == "$1" ]]; then
            echo "$id"
            return 0
        fi
    done < <(nmcli -t -f UUID,TYPE connection show | awk -F: '$2 == "802-11-wireless" { print $1 }')
    return 1
}

setup_wifi() {
    local base second changes check second_uuid

    read_current_network
    base="${current_ssid%-5G}"
    visible="$(nmcli -e no -t -f SSID device wifi list ifname "$device" --rescan yes)"
    if [[ "$current_ssid" == "$base" ]]; then second="$base-5G"; else second="$base"; fi
    preferred="$base-5G"
    names=("$current_ssid")
    if in_range "$second"; then
        names+=("$second")
    else
        echo "'$second' is not in range; setting up only '$current_ssid'."
        # A saved NAME-5G stays the preferred one while it is out of range.
        uuid_of "$second" >/dev/null || preferred="$current_ssid"
    fi

    # Build and check the new files in a private copy first.
    work_dir="$(sudo mktemp -d)"
    sudo mkdir -p "$work_dir/etc"
    sudo cp -a /etc/netplan "$work_dir/etc/"
    changes="$(settings_json "${names[@]}" | update_netplan_files "$work_dir/etc/netplan")"
    if [[ -z "$changes" ]]; then
        echo "Already set up: ${names[*]}. Nothing was changed."
        return
    fi
    if ! check="$(sudo netplan generate --root-dir "$work_dir" 2>&1)" ||
        grep -qiE 'error|conflict' <<<"$check"; then
        echo "$check" >&2
        die "netplan did not accept the new settings. Nothing was changed."
    fi
    echo "$changes"
    if [[ "$action" == dry-run ]]; then
        echo "Dry run: nothing was changed."
        return
    fi

    backup_dir="/var/backups/netplan-$(date +%Y%m%d-%H%M%S)"
    sudo install -d -m 0700 "$backup_dir"
    sudo rsync -a /etc/netplan "$backup_dir/"
    sudo rsync -a --include='netplan-*' --exclude='*' "$CONNECTIONS_DIR/" "$backup_dir/connections/"
    restore_needed=1
    sudo rsync -a --checksum --delete "$work_dir/etc/netplan/" /etc/netplan/
    { sudo netplan generate && reload_connections; } ||
        die "NetworkManager did not accept the new settings."
    connect "$current_uuid" || die "could not reconnect to '$current_ssid'."
    router_answers || die "the router cannot be reached with the new settings."

    if [[ "${#names[@]}" == 2 ]]; then
        # The shared password is only an assumption until this works.
        echo "Trying '$second'..."
        second_uuid="$(uuid_of "$second")" || die "'$second' was not saved."
        if ! connect "$second_uuid" || ! router_answers; then
            die "could not connect to '$second'. Does it use the same password?"
        fi
        if [[ "$current_ssid" == "$preferred" ]]; then
            connect "$current_uuid" || die "could not switch back to '$current_ssid'."
            router_answers || die "the router cannot be reached on '$current_ssid'."
        fi
    fi
    restore_needed=0

    echo "Done. Connected to $(nmcli -g GENERAL.CONNECTION device show "$device") with the address $STATIC_IP."
    echo "The previous settings are in $backup_dir (readable by root only; they include the Wi-Fi password)."
}

[[ $# -le 1 ]] || { usage >&2; exit 2; }

case "${1:-}" in
    -a | --apply) action=apply ;;
    -n | --dry-run) action=dry-run ;;
    -h | --help | "") usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
esac

for command in netplan nmcli python3 rsync; do
    command -v "$command" >/dev/null || die "$command is required."
done
trap finish EXIT
setup_wifi
