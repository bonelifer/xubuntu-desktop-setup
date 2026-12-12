#!/usr/bin/bash
#
# Script: install-us-locale.sh
# Description: Makes US English (en_US.UTF-8) the default and only locale.
#
# Steps:
#   1. Turn off every locale in /etc/locale.gen except en_US.UTF-8.
#   2. Purge the installed language packs and the British word list. The
#      packs list extra locales in /var/lib/locales/supported.d (the English
#      one adds en_GB, en_AU, en_CA, ...), which come back on every rebuild
#      while the packs are installed. en_US does not need a pack.
#   3. Rebuild the locales.
#   4. Set LANG=en_US.UTF-8 as the system default and turn off any other
#      language or LC_* setting there.
#   5. Check the result.
#
# C, C.utf8 and POSIX are built into the system and stay. Translation files
# in /usr/share/locale belong to each program's package and are left alone.
# Programs that are already open use the change after the next login.
#
# Options:
#   -n, --dry-run   Show what would change; change nothing
#   -h, --help      Show this help
#
# With no options it applies the change, like the other modules
# install-main.sh runs. It is safe to run again.
#
# Exit: 0 on success, 1 on failure.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"

KEEP_LOCALE="en_US.UTF-8"
KEEP_ENTRY="$KEEP_LOCALE UTF-8"
LOCALE_GEN_FILE="/etc/locale.gen"
LOCALE_CONF_FILE="/etc/locale.conf"

dry_run=false

usage() {
    sed -n '3,28p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

parse_args() {
    while [ "$#" -gt 0 ]; do
        case "$1" in
            -n|--dry-run) dry_run=true; shift ;;
            -h|--help) usage; exit 0 ;;
            *) die "Unknown argument: $1 (see --help)" ;;
        esac
    done
}

# Prints the available locales other than en_US.UTF-8 and the built-in ones.
list_extra_locales() {
    locale -a | grep -vxE 'C|C\.utf8|POSIX|en_US\.utf8' || true
}

# Prints the installed language packs and British word lists.
list_extra_packages() {
    dpkg-query -W -f='${db:Status-Abbrev} ${Package}\n' \
        'language-pack-*' 'wbritish*' 2>/dev/null |
        awk '$1 == "ii" {print $2}' || true
}

# Stops if purging the given packages would remove any other package.
# Arguments: <package>...
check_purge_is_safe() {
    local simulation removed package
    simulation="$(apt-get -s purge "$@")" ||
        die "apt could not work out how to remove: $*"
    removed="$(awk '$1 == "Purg" || $1 == "Remv" {print $2}' <<<"$simulation")"
    for package in $removed; do
        if [[ " $* " != *" $package "* ]]; then
            die "Removing the language packs would also remove $package. Nothing was changed."
        fi
    done
}

# Prints locale.gen with en_US.UTF-8 as the only active entry.
render_locale_gen() {
    awk -v keep="$KEEP_ENTRY" '
        {
            entry = $0
            sub(/^[# \t]+/, "", entry)
            sub(/[ \t]+$/, "", entry)
        }
        entry == keep { if (!found) print keep; found = 1; next }
        /^[ \t]*(#|$)/ { print; next }
        { print "# " $0 }
        END { if (!found) print keep }
    ' "$LOCALE_GEN_FILE"
}

# Replaces locale.gen in one step, so it is never left half-written.
write_locale_gen() {
    local content
    content="$(render_locale_gen)"
    printf '%s\n' "$content" | sudo tee "$LOCALE_GEN_FILE.new" >/dev/null
    sudo chmod 0644 "$LOCALE_GEN_FILE.new"
    sudo mv -f "$LOCALE_GEN_FILE.new" "$LOCALE_GEN_FILE"
}

verify_result() {
    local extra settings
    locale -a | grep -qx 'en_US\.utf8' || die "$KEEP_LOCALE is not available."

    extra="$(list_extra_locales | paste -sd ' ')"
    if [ -n "$extra" ]; then
        die "These locales are still installed: $extra"
    fi

    settings="$(grep -E '^[[:space:]]*[A-Z_]+=' "$LOCALE_CONF_FILE" || true)"
    if [ "$settings" != "LANG=$KEEP_LOCALE" ]; then
        die "$LOCALE_CONF_FILE does not set only LANG=$KEEP_LOCALE."
    fi
}

main() {
    parse_args "$@"
    require_ubuntu_2604
    require_cmd apt-get awk dpkg-query locale locale-gen sudo update-locale

    local extra
    local -a packages
    extra="$(list_extra_locales | paste -sd ' ')"
    mapfile -t packages < <(list_extra_packages)
    if [ "${#packages[@]}" -gt 0 ]; then
        check_purge_is_safe "${packages[@]}"
    fi

    log "Locales to remove: ${extra:-none}"
    log "Packages to purge: ${packages[*]:-none}"
    log "System default: LANG=$KEEP_LOCALE"
    if "$dry_run"; then
        log "Dry run: nothing was changed."
        return
    fi

    write_locale_gen
    if [ "${#packages[@]}" -gt 0 ]; then
        sudo apt-get purge -y "${packages[@]}"
    fi
    sudo locale-gen
    sudo update-locale --reset "LANG=$KEEP_LOCALE"

    verify_result
    log "$KEEP_LOCALE is now the default and only locale. Log out and back in to use it everywhere."
}

main "$@"
