#!/usr/bin/bash
#
# Script: utilities/set-wifi-ip.sh
# Description: Manual utility (not run by install-main.sh). Sets the static
#              address 192.168.1.80 on the active Wi-Fi connection, or returns
#              it to DHCP. Uses NetworkManager, so the setting survives
#              reboots and applies only to the Wi-Fi network you are connected
#              to when you run it. The gateway, prefix length and DNS servers
#              are copied from the current connection. If the new settings
#              fail, the previous ones are restored.
#
# Usage:
#   utilities/set-wifi-ip.sh OPTION
#
# Options:
#   -s, --set    Use the static address on the active Wi-Fi network
#   -d, --dhcp   Return the active Wi-Fi network to automatic addressing (DHCP)
#   -h, --help   Show this help

set -Eeuo pipefail

readonly STATIC_IP="192.168.1.80"

usage() {
    cat <<USAGE
Usage: ${0##*/} OPTION

  -s, --set     Use the static address ${STATIC_IP} on the active Wi-Fi network
  -d, --dhcp    Return the active Wi-Fi network to automatic addressing (DHCP)
  -h, --help    Show this help
USAGE
}

die() {
    echo "Error: $*" >&2
    exit 1
}

# Find the connected Wi-Fi device and the UUID of its saved connection.
find_wifi() {
    device="$(nmcli -t -f DEVICE,TYPE,STATE device |
        awk -F: '$2 == "wifi" && $3 == "connected" && !found { print $1; found = 1 }')"
    [[ -n "$device" ]] || die "no connected Wi-Fi device found."
    uuid="$(nmcli -g GENERAL.CON-UUID device show "$device")"
    name="$(nmcli -g connection.id connection show "$uuid")"
}

# Apply IPv4 settings and reconnect. Inputs: method, address, gateway, DNS.
apply_ipv4() {
    nmcli connection modify "$uuid" \
        ipv4.method "$1" \
        ipv4.addresses "$2" \
        ipv4.gateway "$3" \
        ipv4.dns "$4" &&
        nmcli --wait 30 connection up "$uuid" ifname "$device" >/dev/null
}

set_static() {
    local current prefix gateway dns
    local old_method old_addresses old_gateway old_dns

    current="$(nmcli -g IP4.ADDRESS device show "$device")"
    current="${current%% *}"
    gateway="$(nmcli -g IP4.GATEWAY device show "$device")"
    # nmcli separates multiple values with " | "; the setting takes spaces.
    dns="$(nmcli -g IP4.DNS device show "$device" | tr -s '| ' ' ')"
    prefix="${current#*/}"

    [[ -n "$current" && -n "$gateway" ]] ||
        die "could not read the current address and gateway."
    # Guards against running this on a different network, such as a hotspot.
    [[ "$prefix" == 24 && "${gateway%.*}" == "${STATIC_IP%.*}" ]] ||
        die "'$name' (gateway $gateway/$prefix) is not the ${STATIC_IP%.*}.0/24 network."

    if [[ "${current%/*}" != "$STATIC_IP" ]] &&
        ping -c 2 -W 1 "$STATIC_IP" >/dev/null 2>&1; then
        die "$STATIC_IP is already in use by another device."
    fi

    old_method="$(nmcli -g ipv4.method connection show "$uuid")"
    old_addresses="$(nmcli -g ipv4.addresses connection show "$uuid")"
    old_gateway="$(nmcli -g ipv4.gateway connection show "$uuid")"
    old_dns="$(nmcli -g ipv4.dns connection show "$uuid")"

    echo "Setting '$name' to $STATIC_IP/$prefix (gateway $gateway, DNS ${dns:-none})..."
    if ! apply_ipv4 manual "$STATIC_IP/$prefix" "$gateway" "$dns" ||
        ! ping -c 3 -W 2 "$gateway" >/dev/null 2>&1; then
        echo "The router is not reachable; restoring the previous settings..." >&2
        apply_ipv4 "$old_method" "$old_addresses" "$old_gateway" "$old_dns" ||
            die "restore failed. Check '$name' in your network settings."
        die "static address was not applied; previous settings restored."
    fi
    echo "Done. $device is now $STATIC_IP."
}

set_dhcp() {
    echo "Returning '$name' to DHCP..."
    apply_ipv4 auto "" "" "" || die "could not reconnect using DHCP."
    echo "Done. $device is now $(nmcli -g IP4.ADDRESS device show "$device")."
}

[[ $# -le 1 ]] || { usage >&2; exit 2; }

case "${1:-}" in
    -s | --set) action=set_static ;;
    -d | --dhcp) action=set_dhcp ;;
    -h | --help | "") usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
esac

command -v nmcli >/dev/null || die "nmcli (NetworkManager) is required."
find_wifi
"$action"
