#!/usr/bin/bash
# Saves everything a script prints to a file in logs/, while still showing it
# on screen. Source this after lib/common.sh and setting SCRIPT_DIR.

# Runs the calling script again with its output recorded, then exits with that
# run's exit status. Returns, so the script continues without a log, if a log
# is already being recorded or one cannot be created.
# Arguments: <log name> <script path> [script arguments...]
#
# `script` gives the run a real terminal, unlike a pipe to tee, so package
# configuration dialogs, password prompts and progress bars still work. Only
# what appears on screen is saved, so hidden input such as passwords is not.
record_run_log() {
    local name="$1" log_dir="$SCRIPT_DIR/logs"
    shift
    [ -n "${RUN_LOG_FILE:-}" ] && return

    local log_file command status
    log_file="$log_dir/$name-$(date +%Y-%m-%d_%H%M%S).log"
    # Readable only by this user: the output can hold usernames and paths.
    if ! command -v script &>/dev/null || ! mkdir -p "$log_dir" ||
        ! (umask 077 && : >"$log_file"); then
        log_error "Could not create a log in $log_dir; continuing without one."
        return
    fi

    # script runs the command through $SHELL. Use bash for the quoting below,
    # and give the recorded run the user's own value back.
    printf -v command '%q ' env "SHELL=${SHELL:-/usr/bin/bash}" \
        "RUN_LOG_FILE=$log_file" bash "$@"
    SHELL=/usr/bin/bash script --quiet --return --flush --command "$command" "$log_file"
    status=$?

    clean_run_log "$log_file"
    log "Log saved to: $log_file"
    exit "$status"
}

# Removes terminal control codes and overwritten progress lines from a log.
# The original is kept if that fails.
# Arguments: <log file>
clean_run_log() {
    local log_file="$1" clean_file="$1.tmp"
    local esc=$'\e' bell=$'\a'
    if (umask 077 && LC_ALL=C sed -E \
        -e "s/${esc}\][^$bell$esc]*($bell|$esc\\\\)//g" \
        -e "s/${esc}\[[0-9;?<=>]*[ -\/]*[@-~]//g" \
        -e "s/${esc}[()][A-Za-z0-9]//g" \
        -e "s/${esc}[=>78cDEHM]//g" \
        -e 's/\r+$//' \
        -e 's/.*\r//' \
        "$log_file" >"$clean_file"); then
        mv -f -- "$clean_file" "$log_file"
    else
        rm -f -- "$clean_file"
    fi
}
