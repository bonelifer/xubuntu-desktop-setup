#!/usr/bin/bash
#
# Script: files/docker-missing-address.sh
# Description: Start Docker containers that failed because their address was
#              not up yet. Installed by install-docker.sh as the NetworkManager
#              dispatcher script 90-docker-missing-address.
#
# Docker tries each container once at boot. A container published on a LAN
# address fails with "cannot assign requested address" when the network is
# not connected yet, and Docker does not try again. NetworkManager runs this
# script on every network change; when a connection comes up, it starts the
# containers that stopped with that error. Containers stopped by hand have
# no such error and are left alone.
#
# Inputs:  $1 interface name, $2 NetworkManager action
# Output:  one log line per container (journalctl -t docker-missing-address)
set -Eeuo pipefail

interface="${1:-}"
action="${2:-}"

[ "$action" = "up" ] || exit 0

# Docker's and libvirt's own interfaces also report "up". Ignoring them keeps
# a failed start from triggering this script again.
case "$interface" in
    lo|docker*|br-*|veth*|virbr*) exit 0 ;;
esac

log() {
    logger -t docker-missing-address -- "$1"
}

# At boot the network may connect while Docker is still starting. Docker
# counts as active only after it has tried every container.
for _ in $(seq 1 60); do
    systemctl --quiet is-active docker.service && break
    sleep 1
done
systemctl --quiet is-active docker.service || exit 0

while read -r id; do
    [ -n "$id" ] || continue
    details="$(docker inspect --format '{{.State.Running}} {{.Name}} {{.State.Error}}' "$id")" || continue
    case "$details" in
        "false "*"cannot assign requested address"*) ;;
        *) continue ;;
    esac
    name="$(cut -d' ' -f2 <<<"$details")"
    if timeout 60 docker start "$id" >/dev/null 2>&1; then
        log "started ${name#/} after $interface came up"
    else
        log "could not start ${name#/} after $interface came up"
    fi
done < <(docker ps --all --quiet --no-trunc)
