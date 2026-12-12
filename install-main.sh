#!/usr/bin/bash
#
# Script: install-main.sh
# Description:
# Orchestrates the setup of a new Ubuntu/Xubuntu system by:
# 0. Installing curl and rsync, which a fresh install may not have.
# 1. Enabling universe/multiverse and the third-party vendor repos (no PPAs;
#    those are added only by the optional --with-ppas and --with-chromium
#    modules).
# 2. Refreshing package lists and performing a full upgrade.
# 3. Installing the core package set (packages.conf), PHP, DVD codecs, fonts,
#    topgrade, and Node.js.
# 4. Installing Snap and Flatpak packages (packages.conf).
# 5. Running each core install-*.sh module (packages.conf: CORE_MODULES).
# 6. Optionally running hardware-specific/security-sensitive modules when
#    explicitly requested with --with-<name> (packages.conf: OPTIONAL_MODULES).
#    --list and --only run just the chosen ones and skip every other step.
# 7. With --with-restore only, restoring user data (perform_restore.sh) as
#    the very last step, after everything is installed. No other install
#    script restores user data.
#
# A package, repository or module that fails does not stop the install: it is
# recorded, the rest continues, and the failures are listed at the end. Only
# problems that would break every later step stop it early: the wrong Ubuntu
# release, no sudo, curl or rsync missing, or an apt/dpkg state that cannot be
# repaired. An empty package list in packages.conf is skipped.
#
# The output of each run is saved to logs/install-<date>_<time>.log.
#
# Usage:
#   ./install-main.sh [--with-<optional-module> ...]  full install
#   ./install-main.sh -l|--list                       choose from a menu
#   ./install-main.sh -o|--only <name>[,<name>...]    run only these
#   ./install-main.sh -h|--help
#
# Exit: 0 if everything succeeded or the menu was cancelled, 1 if anything
# failed, 130 if interrupted.

# No `set -e`: lib/install-steps.sh checks each step and continues after a
# failure.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh" || exit 1
# shellcheck source=lib/install-steps.sh
source "$SCRIPT_DIR/lib/install-steps.sh" || exit 1
# shellcheck source=lib/run-log.sh
source "$SCRIPT_DIR/lib/run-log.sh" || exit 1
# shellcheck source=packages.conf
source "$SCRIPT_DIR/packages.conf" || exit 1

usage() {
    cat <<EOF
Usage: $(basename "$0") [--with-<optional-module> ...]
       $(basename "$0") -l|--list
       $(basename "$0") -o|--only <name>[,<name>...]
       $(basename "$0") -h|--help

With no options, runs the full install without any optional module.

  --with-<name>       Full install plus this optional module. Repeatable.
  -l, --list          Choose optional modules from a menu and run only those.
                      Prints this text if not run in a terminal.
  -o, --only <names>  Run only these optional modules, separated by commas.
  -h, --help          Show this help.

Optional modules (skipped unless requested):
$(for key in "${!OPTIONAL_MODULES[@]}"; do echo "  --with-$key  (${OPTIONAL_MODULES[$key]})"; done | sort)

Names for --only, in the order they run:
$(for entry in "${OPTIONAL_MENU[@]}"; do printf '  %-20s %s\n' "${entry%%|*}" "${entry#*|}"; done)
EOF
}

# Sets only_modules from a comma-separated list of OPTIONAL_MENU names, in
# menu order and without duplicates. Stops on an unknown name.
# Arguments: <names>
parse_only_modules() {
    local -a names
    local -A wanted=()
    local name entry
    IFS=',' read -r -a names <<<"$1"
    for name in "${names[@]}"; do
        name="${name//[[:space:]]/}"
        [ -n "$name" ] && wanted[$name]=1
    done
    [ "${#wanted[@]}" -gt 0 ] || die "--only needs at least one name (see --help)"
    if [ -n "${wanted[restore]+set}" ]; then
        die "restore cannot be used with --only; run ./perform_restore.sh instead."
    fi

    only_modules=()
    for entry in "${OPTIONAL_MENU[@]}"; do
        name="${entry%%|*}"
        if [ -n "${wanted[$name]+set}" ]; then
            only_modules+=("$name")
            unset "wanted[$name]"
        fi
    done
    if [ "${#wanted[@]}" -gt 0 ]; then
        die "Unknown optional module: ${!wanted[*]} (see --help)"
    fi
}

# Lets the user tick optional modules in a menu, then asks for confirmation.
# Sets only_modules. Exits without changing anything if cancelled.
choose_modules() {
    local -a items=()
    local entry name choice confirmation
    command -v whiptail &>/dev/null ||
        die "The menu needs whiptail (sudo apt install whiptail). Or use --only (see --help)."
    for entry in "${OPTIONAL_MENU[@]}"; do
        items+=("${entry%%|*}" "${entry#*|}" OFF)
    done

    # whiptail draws on stdout and prints the choice on stderr, so swap them.
    choice="$(whiptail --title "Optional installs" --separate-output \
        --checklist "Only what you tick is installed.\nSpace: tick   Tab: buttons   Enter: continue" \
        19 76 "${#OPTIONAL_MENU[@]}" "${items[@]}" 3>&1 1>&2 2>&3)"
    case "$?" in
        0) ;;
        1) choice="" ;;
        *)
            # Esc gives the same status as an error, which leaves a message.
            [ -z "$choice" ] || die "The menu could not be shown: $choice"
            ;;
    esac
    if [ -z "$choice" ]; then
        log "Nothing selected; nothing was changed."
        exit 0
    fi
    parse_only_modules "${choice//$'\n'/,}"

    log "These will run, in this order:"
    for entry in "${OPTIONAL_MENU[@]}"; do
        for name in "${only_modules[@]}"; do
            [ "$name" = "${entry%%|*}" ] && printf '  %-20s %s\n' "$name" "${entry#*|}"
        done
    done
    read -r -p "Continue? [y/N] " confirmation
    if [[ ! "$confirmation" =~ ^[Yy]([Ee][Ss])?$ ]]; then
        log "Cancelled; nothing was changed."
        exit 0
    fi
}

with_modules=()
only_modules=()
show_menu=false
run_args=("$@")
while [ "$#" -gt 0 ]; do
    case "$1" in
        -h|--help)
            usage
            exit 0
            ;;
        -l|--list)
            show_menu=true
            ;;
        -o|--only)
            [ "$#" -ge 2 ] || die "$1 needs at least one name (see --help)"
            parse_only_modules "$2"
            shift
            ;;
        --only=*)
            parse_only_modules "${1#--only=}"
            ;;
        --with-*)
            key="${1#--with-}"
            if [ -z "${OPTIONAL_MODULES[$key]+set}" ]; then
                die "Unknown optional module: $key (see --help)"
            fi
            with_modules+=("$key")
            ;;
        *)
            die "Unknown argument: $1 (see --help)"
            ;;
    esac
    shift
done

if $show_menu && [ "${#only_modules[@]}" -gt 0 ]; then
    die "Use either --list or --only, not both."
fi
if [ "${#with_modules[@]}" -gt 0 ] &&
    { $show_menu || [ "${#only_modules[@]}" -gt 0 ]; }; then
    die "--with-<name> adds to a full install, so it cannot be combined with --list or --only."
fi
if $show_menu && { [ ! -t 0 ] || [ ! -t 1 ]; }; then
    usage
    exit 0
fi

require_ubuntu_2604
require_not_root
require_cmd sudo wget

if $show_menu; then
    choose_modules
    # The logged run below starts this script again; pass it the choice, so
    # the menu is not shown twice.
    run_args=(--only "$(IFS=','; printf '%s' "${only_modules[*]}")")
fi

# From here on, everything printed is also saved to logs/install-<date>.log.
record_run_log install "$SCRIPT_DIR/install-main.sh" "${run_args[@]}"

add_apt_source() {
    # add_apt_source <list-name> <deb-line...>
    local list_name="$1"
    shift
    printf '%s\n' "$@" | sudo tee "/etc/apt/sources.list.d/${list_name}.list" >/dev/null
}

add_keyed_repo() {
    # add_keyed_repo <name> <key-url> <deb-line>
    local name="$1" key_url="$2" deb_line="$3"
    local keyring="/etc/apt/keyrings/${name}.gpg"
    local key_file="$STEP_STATE_DIR/${name}.key"
    # Download first, so a failed download keeps a key from an earlier run.
    curl -fsSL --max-time 60 -o "$key_file" "$key_url"
    sudo mkdir -p /etc/apt/keyrings
    sudo gpg --dearmor --yes -o "$keyring" "$key_file"
    add_apt_source "$name" "${deb_line/signed-by:/signed-by=$keyring}"
    # Fails if apt cannot use the repository; run_step then disables it.
    sudo apt-get update
}

install_prerequisites() {
    log "Installing curl and rsync..."
    # Neither is guaranteed on Ubuntu 26.04: no Xubuntu/Ubuntu metapackage
    # depends on curl, and rsync is only a Recommends of ubuntu-standard.
    # curl is needed below for repo signing keys; rsync by the backup and
    # restore scripts.
    run_step "apt package list update" sudo apt-get update
    sudo apt-get install -y curl rsync ||
        stop_install "Could not install curl and rsync, which later steps need."
}

enable_base_repos() {
    log "Enabling universe/multiverse components..."
    # Ubuntu 26.04 keeps its archive in DEB822 format in
    # /etc/apt/sources.list.d/ubuntu.sources, so the components are enabled
    # there instead of in a separate .list file that would duplicate it.
    # add-apt-repository edits ubuntu.sources and is a no-op when a
    # component is already enabled. The Canonical partner repo is gone.
    sudo add-apt-repository -y -n universe
    sudo add-apt-repository -y -n multiverse
    # Remove the .list file earlier versions of this script wrote.
    sudo rm -f /etc/apt/sources.list.d/ubuntu-extra-components.list
}

add_third_party_repos() {
    log "Adding third-party keyed repositories..."
    # Note: WineHQ and Webmin repos are intentionally NOT added here.
    # install-winehq.sh and install-webmin.sh (both CORE_MODULES) own those
    # repos end-to-end so there is exactly one place each is configured.

    run_step "apt repository: yarn" add_keyed_repo yarn https://dl.yarnpkg.com/debian/pubkey.gpg \
        "deb [signed-by:] https://dl.yarnpkg.com/debian/ stable main"

    run_step "apt repository: onedrive" add_keyed_repo onedrive https://download.opensuse.org/repositories/home:/npreining:/debian-ubuntu-onedrive/xUbuntu_26.04/Release.key \
        "deb [signed-by:] https://download.opensuse.org/repositories/home:/npreining:/debian-ubuntu-onedrive/xUbuntu_26.04/ ./"

    run_step "apt repository: systray-x" add_keyed_repo systray-x https://download.opensuse.org/repositories/home:/Ximi1970:/Mozilla:/Add-ons/xUbuntu_26.04/Release.key \
        "deb [signed-by:] https://download.opensuse.org/repositories/home:/Ximi1970:/Mozilla:/Add-ons/xUbuntu_26.04 ./"

    # Key file name from Spotify's Linux download page; it changes when
    # Spotify rotates the key.
    run_step "apt repository: spotify" add_keyed_repo spotify https://download.spotify.com/debian/pubkey_5384CE82BA52C83A.asc \
        "deb [signed-by:] https://repository.spotify.com stable non-free"
}

install_msfonts() {
    echo "ttf-mscorefonts-installer msttcorefonts/accepted-mscorefonts-eula select true" | sudo debconf-set-selections
    sudo apt-get install -y ttf-mscorefonts-installer
}

add_nodesource_repo() {
    curl -fsSL https://deb.nodesource.com/setup_current.x | sudo -E bash -
}

install_core_packages() {
    log "Refreshing package list and performing full upgrade..."
    run_step "apt package list update" sudo apt update
    run_step "system upgrade (apt full-upgrade)" sudo apt -y full-upgrade

    install_apt_packages "core packages" "${APT_PACKAGES[@]}"

    install_apt_packages "PHP packages" "${PHP_PACKAGES[@]}"
    if dpkg -s php8.5-fpm &>/dev/null; then
        run_step "restart of php8.5-fpm" sudo systemctl restart php8.5-fpm.service
    fi

    install_apt_packages "development tools" "${DEV_PACKAGES[@]}"

    install_apt_packages "DVD integration" libdvd-pkg libdvdread8t64
    if dpkg -s libdvd-pkg &>/dev/null; then
        run_step "DVD codec setup (libdvd-pkg)" sudo dpkg-reconfigure libdvd-pkg
    fi

    log "Accepting ttf-mscorefonts-installer EULA and installing..."
    run_step "apt package: ttf-mscorefonts-installer" install_msfonts

    log "Installing topgrade via Cargo..."
    run_step "topgrade (cargo)" cargo install --locked --version 17.17.0 topgrade
    export PATH="$PATH:$HOME/.cargo/bin"

    log "Installing Node.js via NodeSource..."
    run_step "apt repository: NodeSource (Node.js)" add_nodesource_repo

    local -a purge_packages=("${APT_PURGE_PACKAGES[@]}")
    if [ "${#purge_packages[@]}" -gt 0 ]; then
        log "Purging unwanted packages..."
        run_step "removal of unwanted packages" sudo apt purge -y "${purge_packages[@]}"
    else
        log "No packages to purge listed, skipping."
    fi
}

install_snaps() {
    # Copied so that a list deleted from packages.conf counts as empty.
    local -a snaps=("${SNAP_PACKAGES[@]}") classic_snaps=("${SNAP_CLASSIC_PACKAGES[@]}")
    local entry name channel flags
    if [ $((${#snaps[@]} + ${#classic_snaps[@]})) -eq 0 ]; then
        log "No snap packages listed, skipping."
        return
    fi
    if ! command -v snap &>/dev/null; then
        record_failure "all snap packages (the snap command is missing)"
        return
    fi

    log "Installing snap packages..."
    run_step "snap refresh" sudo snap refresh
    for name in "${snaps[@]}"; do
        run_step "snap: $name" sudo snap install "$name"
    done
    for entry in "${classic_snaps[@]}"; do
        IFS=':' read -r name channel flags <<<"$entry"
        # shellcheck disable=SC2086
        run_step "snap: $name" sudo snap install "$name" ${channel:+--channel="$channel"} $flags
    done
}

# Installs the Flatpaks listed in packages.conf, system-wide.
install_listed_flatpaks() {
    local -a flatpaks=("${FLATPAK_PACKAGES[@]}")
    local entry remote app
    if [ "${#flatpaks[@]}" -eq 0 ]; then
        log "No flatpak packages listed, skipping."
        return
    fi

    log "Installing flatpak packages..."
    run_step "Flathub setup (system-wide)" \
        flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
    for entry in "${flatpaks[@]}"; do
        IFS=':' read -r remote app <<<"$entry"
        run_step "flatpak: $app" flatpak install -y "$remote" "$app"
    done
}

install_keepassxc() {
    flatpak remote-add --user --if-not-exists flathub \
        https://dl.flathub.org/repo/flathub.flatpakrepo
    flatpak install --user -y flathub org.keepassxc.KeePassXC
}

install_flatpaks() {
    if ! command -v flatpak &>/dev/null; then
        record_failure "all flatpak packages, including KeePassXC (the flatpak command is missing)"
        return
    fi
    install_listed_flatpaks
    log "Installing KeePassXC..."
    run_step "flatpak: org.keepassxc.KeePassXC (--user)" install_keepassxc
}

run_core_modules() {
    log "Running core install modules..."
    local module
    for module in "${CORE_MODULES[@]}"; do
        local module_path="$SCRIPT_DIR/$module"
        if [ -f "$module_path" ]; then
            log "--- $module ---"
            run_step "module: $module" bash "$module_path"
        else
            record_failure "module: $module (file not found)"
        fi
    done
}

# Runs the given optional modules.
# Arguments: [names from OPTIONAL_MODULES...]
run_optional_modules() {
    local key
    for key in "$@"; do
        # restore runs last, in run_restore_if_requested.
        [ "$key" = "restore" ] && continue
        local module="${OPTIONAL_MODULES[$key]}"
        local module_path="$SCRIPT_DIR/$module"
        log "--- optional: $module ---"
        run_step "module: $module" bash "$module_path"
    done
}

# Restore user data only when --with-restore was given. Runs after every
# install step, so packages installed later cannot overwrite restored
# configs. A failed install step does not prevent the restore.
run_restore_if_requested() {
    local key
    for key in "${with_modules[@]}"; do
        if [ "$key" = "restore" ]; then
            log "--- optional: ${OPTIONAL_MODULES[restore]} ---"
            run_step "module: ${OPTIONAL_MODULES[restore]}" \
                bash "$SCRIPT_DIR/${OPTIONAL_MODULES[restore]}"
            return
        fi
    done
}

# Runs only the modules chosen with --list or --only.
run_only_modules() {
    if ! command -v curl &>/dev/null; then
        # Several modules download with curl, which a fresh install may lack.
        log "Installing curl..."
        run_step "apt package list update" sudo apt-get update
        sudo apt-get install -y curl ||
            stop_install "Could not install curl, which the optional modules need."
    fi
    run_optional_modules "${only_modules[@]}"
    print_failure_summary || exit 1
    log "The selected optional modules are done."
}

main() {
    sudo true || die "This script needs sudo access."
    init_install_steps

    if [ "${#only_modules[@]}" -gt 0 ]; then
        run_only_modules
        return
    fi

    install_prerequisites
    run_step "universe/multiverse components" enable_base_repos
    add_third_party_repos
    install_core_packages
    install_snaps
    install_flatpaks
    run_core_modules
    run_optional_modules "${with_modules[@]}"
    run_restore_if_requested

    if command -v thunar &>/dev/null && [ -n "${DISPLAY:-}" ]; then
        # Keep it open when the log recording ends and closes its terminal:
        # ignore the hangup signal, then move it to its own session.
        trap '' HUP
        setsid thunar "$SCRIPT_DIR/notes" </dev/null &>/dev/null &
    fi

    print_failure_summary || exit 1
    log "install-main.sh complete."
}

main
