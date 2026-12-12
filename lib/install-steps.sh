#!/usr/bin/bash
# Step runner for install-main.sh: runs each install step on its own, records
# the ones that fail, repairs apt afterwards, and prints a summary at the end.
# Source this after lib/common.sh, then call init_install_steps.
#
# The calling script must not use `set -e`: these functions check each exit
# status themselves.

APT_SOURCES_DIR="/etc/apt/sources.list.d"

# One line per failure, printed by print_failure_summary.
FAILED_STEPS=()

# Exit status of the last run_step call.
STEP_STATUS=0

# Prepares the temporary state the other functions use.
init_install_steps() {
    STEP_STATE_DIR="$(mktemp -d)" || die "Could not create a temporary directory."
    trap 'rm -rf -- "$STEP_STATE_DIR"' EXIT
    # Ctrl-C stops the whole install, not only the running step.
    trap 'stop_interrupted' INT TERM

    touch "$STEP_STATE_DIR/step-start"
    # Packages present before the install. repair_packages never removes these.
    dpkg-query -W -f='${binary:Package}\n' | sort >"$STEP_STATE_DIR/packages-before"
}

record_failure() {
    log_error "Failed: $*"
    FAILED_STEPS+=("$*")
}

# Prints the recorded failures. Returns 1 if there were any.
print_failure_summary() {
    local failure
    [ "${#FAILED_STEPS[@]}" -eq 0 ] && return 0

    {
        printf '\n%s\n' "${#FAILED_STEPS[@]} item(s) failed:"
        for failure in "${FAILED_STEPS[@]}"; do
            printf '  - %s\n' "$failure"
        done
        printf '%s\n' "See the errors above for the causes. Retry the failed items on their own" \
            "(for example: sudo apt install NAME, or ./install-NAME.sh)."
    } >&2
    return 1
}

# Stops the install for a problem that would make every later step fail.
stop_install() {
    log_error "$*"
    print_failure_summary
    exit 1
}

stop_interrupted() {
    trap - INT TERM
    log_error "Interrupted."
    print_failure_summary
    exit 130
}

# A command stopped with Ctrl-C under sudo reports 130 without this script
# receiving the signal itself.
stop_if_interrupted() {
    if [ "$1" -eq 130 ]; then
        stop_interrupted
    fi
}

# Runs one step; if it fails, records it and repairs apt so the next step can
# run. The result is in STEP_STATUS.
# Arguments: <label for the summary> <command or function> [arguments...]
#
# The command runs with `set -e` in a subshell, so it stops at its first
# error. Do not call run_step in an if, && or ||: bash then ignores that
# `set -e`, and errors inside the step go unnoticed.
run_step() {
    local label="$1"
    shift
    touch "$STEP_STATE_DIR/step-start"
    (
        set -e
        "$@"
    )
    STEP_STATUS=$?
    stop_if_interrupted "$STEP_STATUS"
    if [ "$STEP_STATUS" -ne 0 ]; then
        record_failure "$label"
        recover_apt
    fi
}

# Installs apt packages together; if that fails, retries them one at a time
# and records only the ones that fail.
# Arguments: <label> [packages...]
install_apt_packages() {
    local label="$1" package status
    shift
    if [ "$#" -eq 0 ]; then
        log "No $label listed, skipping."
        return
    fi

    log "Installing $label..."
    touch "$STEP_STATE_DIR/step-start"
    sudo apt install -y --install-recommends "$@"
    status=$?
    stop_if_interrupted "$status"
    [ "$status" -eq 0 ] && return

    log_error "Could not install all $label together; trying them one at a time."
    recover_apt
    for package in "$@"; do
        sudo apt install -y --install-recommends "$package"
        status=$?
        stop_if_interrupted "$status"
        if [ "$status" -ne 0 ]; then
            record_failure "apt package: $package"
            recover_apt
        fi
    done
}

# Puts apt back in a usable state after a failed step.
recover_apt() {
    disable_broken_sources
    repair_packages
}

# A repository that a failed step added can make every later `apt update`
# fail. If it does, renames the files that step wrote to *.disabled, which apt
# ignores.
disable_broken_sources() {
    local file
    local -a new_files=()
    while IFS= read -r -d '' file; do
        new_files+=("$file")
    done < <(find "$APT_SOURCES_DIR" -maxdepth 1 -type f \
        \( -name '*.list' -o -name '*.sources' \) ! -name ubuntu.sources \
        -newer "$STEP_STATE_DIR/step-start" -print0)
    [ "${#new_files[@]}" -eq 0 ] && return
    sudo apt-get update && return

    for file in "${new_files[@]}"; do
        sudo mv -- "$file" "$file.disabled"
    done
    if sudo apt-get update; then
        for file in "${new_files[@]}"; do
            record_failure "apt repository, now disabled: $file.disabled"
        done
    else
        # Something else is wrong, so these files are not to blame.
        for file in "${new_files[@]}"; do
            sudo mv -- "$file.disabled" "$file"
        done
    fi
}

# Lists packages that dpkg has not finished installing or configuring.
list_unfinished_packages() {
    dpkg-query -W -f='${db:Status-Abbrev}\t${binary:Package}\n' |
        awk -F '\t' '$1 ~ /^.[HUFWt]/ || $1 ~ /^..R/ { print $2 }'
}

packages_healthy() {
    [ -z "$(list_unfinished_packages)" ] &&
        sudo apt-get -o DPkg::Lock::Timeout=300 check >/dev/null
}

# Finishes interrupted package installs. A package that still cannot be
# configured makes every later apt command fail, so it is removed if this
# install added it. Stops the install if apt stays unusable.
repair_packages() {
    local package
    local -a unfinished
    packages_healthy && return

    log "Repairing the package state..."
    sudo dpkg --configure -a
    sudo apt-get install -f -y
    packages_healthy && return

    mapfile -t unfinished < <(list_unfinished_packages | sort |
        comm -23 - "$STEP_STATE_DIR/packages-before")
    for package in "${unfinished[@]}"; do
        log_error "$package could not be configured; removing it."
        sudo apt-get remove -y "$package"
    done
    packages_healthy && return

    stop_install "apt or dpkg is in a broken state that could not be repaired."
}
