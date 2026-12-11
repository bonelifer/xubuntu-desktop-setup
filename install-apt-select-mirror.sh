#!/usr/bin/bash
#
# Script: install-apt-select-mirror.sh
# Description: Picks the fastest Ubuntu archive mirror by measuring real
#              download speed, then points the main archive entry in
#              /etc/apt/sources.list.d/ubuntu.sources at it. Security
#              updates stay on security.ubuntu.com.
#
# Method (based on the curl transfer-speed approach in Baeldung's
# "Selecting the Fastest Mirror via Command Line in Ubuntu", section 3.3):
#   1. Read Launchpad's mirror list and keep the mirrors in one country
#      whose status is "Up to date".
#   2. Quick pass: download the first 256 KiB of a large index file from
#      every mirror, several at a time, and record the speed.
#   3. Second pass: download up to 10 MiB from the fastest few, which ranks
#      them more reliably than the small sample alone.
#   4. Use the fastest mirror that serves the current release (resolute).
#
# Options:
#   -c, --country NAME   Country as Launchpad names it (default: "United States")
#   -n, --dry-run        Print the ranking only; change nothing
#   -h, --help           Show this help
#
# With no options it selects and applies a mirror, like the other optional
# modules install-main.sh runs (install-main.sh --with-apt-mirror).
#
# Exit: 0 on success, 1 on failure. If `apt update` fails with the new
# mirror, the previous ubuntu.sources is put back.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"
require_ubuntu_2604

LAUNCHPAD_URL="https://launchpad.net/ubuntu/+archivemirrors"
SOURCES_FILE="/etc/apt/sources.list.d/ubuntu.sources"
SERIES="resolute"
# Large (tens of MB) and present on every full archive mirror, so a ranged
# download never runs out of data.
TEST_PATH="dists/$SERIES/Contents-amd64.gz"
QUICK_BYTES=262143          # first 256 KiB
QUICK_TIMEOUT=4             # seconds per mirror
FULL_BYTES=10485759         # first 10 MiB
FULL_TIMEOUT=20             # seconds per mirror
FINALISTS=5
PARALLEL_JOBS=8

country="United States"
dry_run=false

usage() {
    sed -n '3,28p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

parse_args() {
    while [ "$#" -gt 0 ]; do
        case "$1" in
            -c|--country)
                [ "$#" -ge 2 ] || die "$1 needs a country name"
                country="$2"
                shift 2
                ;;
            -n|--dry-run)
                dry_run=true
                shift
                ;;
            -h|--help)
                usage
                exit 0
                ;;
            *)
                die "Unknown argument: $1 (see --help)"
                ;;
        esac
    done
}

# Print the base URL of every up-to-date mirror in $country, one per line,
# preferring https over http. Reads Launchpad's HTML on stdin.
parse_launchpad_mirrors() {
    awk -v want="$country" '
        /<th colspan="2">/ {
            name = $0
            sub(/.*<th colspan="2">/, "", name)
            sub(/<\/th>.*/, "", name)
            in_country = (name == want)
            next
        }
        !in_country { next }
        /<tr>/ { https = ""; http = ""; up = 0 }
        /href="https:\/\// { u = $0; sub(/.*href="/, "", u); sub(/".*/, "", u); https = u }
        /href="http:\/\// { u = $0; sub(/.*href="/, "", u); sub(/".*/, "", u); http = u }
        /distromirrorstatusUP/ { up = 1 }
        /<\/tr>/ {
            if (up && (https != "" || http != "")) print (https != "" ? https : http)
            up = 0
        }
    '
}

# Print "<bytes per second> <mirror>" for one mirror. A failed or timed-out
# download reports the speed reached so far, or 0.
measure_speed() {
    local mirror="$1" last_byte="$2" timeout="$3" speed
    speed="$(curl -s -o /dev/null --max-time "$timeout" -r "0-$last_byte" \
        -w '%{speed_download}' "${mirror%/}/$TEST_PATH" || true)"
    printf '%.0f %s\n' "${speed:-0}" "$mirror"
}
export -f measure_speed
export TEST_PATH

# Rank mirrors (read from stdin) by speed, fastest first.
rank_mirrors() {
    local last_byte="$1" timeout="$2"
    xargs -P "$PARALLEL_JOBS" -I{} bash -c 'measure_speed "$1" "$2" "$3"' _ {} \
        "$last_byte" "$timeout" | sort -rn
}

# True if the mirror serves the release this system runs.
serves_series() {
    curl -fsI --max-time 10 "${1%/}/dists/$SERIES/InRelease" >/dev/null
}

# Point the main archive stanza (the one whose Suites line has no
# -security suite) at the new mirror, keeping every other line.
apply_mirror() {
    local mirror="$1" backup tmp
    [ -f "$SOURCES_FILE" ] || die "$SOURCES_FILE not found."
    backup="/etc/apt/ubuntu.sources.$(date +%Y%m%d-%H%M%S).bak"
    tmp="$(mktemp)"

    awk -v mirror="$mirror" '
        BEGIN { RS = "" }
        {
            if ($0 ~ /(^|\n)Suites:/ && $0 !~ /(^|\n)Suites:[^\n]*-security/) {
                n = split($0, lines, "\n"); out = ""
                for (i = 1; i <= n; i++) {
                    if (lines[i] ~ /^URIs:/) lines[i] = "URIs: " mirror
                    out = out (i > 1 ? "\n" : "") lines[i]
                }
                $0 = out
            }
            printf "%s%s", (NR > 1 ? "\n\n" : ""), $0
        }
        END { print "" }
    ' "$SOURCES_FILE" > "$tmp"

    if ! grep -qF "URIs: $mirror" "$tmp"; then
        rm -f "$tmp"
        die "Could not find the main archive stanza in $SOURCES_FILE; nothing changed."
    fi

    log "Backing up $SOURCES_FILE to $backup..."
    sudo cp -p "$SOURCES_FILE" "$backup"
    sudo install -m 0644 "$tmp" "$SOURCES_FILE"
    rm -f "$tmp"

    log "Updating package lists from $mirror..."
    if ! sudo apt-get update; then
        log_error "apt update failed with $mirror; restoring the previous sources."
        sudo install -m 0644 "$backup" "$SOURCES_FILE"
        sudo apt-get update || true
        exit 1
    fi
}

main() {
    parse_args "$@"
    require_cmd curl awk xargs sort
    $dry_run || require_not_root

    log "Reading Launchpad's mirror list for $country..."
    local mirrors
    mirrors="$(curl -fsSL --max-time 60 "$LAUNCHPAD_URL" | parse_launchpad_mirrors)"
    if [ -z "$mirrors" ]; then
        die "No up-to-date mirrors found for \"$country\". Check the name against $LAUNCHPAD_URL, or Launchpad's page layout may have changed."
    fi
    log "Found $(wc -l <<<"$mirrors") up-to-date mirrors."

    log "Quick speed test (256 KiB each, $PARALLEL_JOBS at a time)..."
    local quick
    quick="$(rank_mirrors "$QUICK_BYTES" "$QUICK_TIMEOUT" <<<"$mirrors")"

    log "Full speed test of the fastest $FINALISTS (up to 10 MiB each)..."
    local finalists ranked
    finalists="$(awk '$1 > 0 { print $2 }' <<<"$quick" | head -n "$FINALISTS")"
    [ -n "$finalists" ] || die "No mirror answered the quick speed test."
    # One at a time, so the finalists do not compete for bandwidth.
    ranked="$(PARALLEL_JOBS=1 rank_mirrors "$FULL_BYTES" "$FULL_TIMEOUT" <<<"$finalists")"

    log ""
    log "Ranking (KiB/s):"
    awk '{ printf "  %8d  %s\n", $1 / 1024, $2 }' <<<"$ranked"

    local best="" speed mirror
    while read -r speed mirror; do
        if [ "$speed" -gt 0 ] && serves_series "$mirror"; then
            best="$mirror"
            break
        fi
        log "Skipping $mirror: no $SERIES release or no response."
    done <<<"$ranked"
    [ -n "$best" ] || die "None of the fastest mirrors serves $SERIES."

    log ""
    log "Fastest mirror: $best"
    if $dry_run; then
        log "Dry run: $SOURCES_FILE not changed."
        return
    fi

    apply_mirror "$best"
    log "Mirror set to $best. Security updates still come from security.ubuntu.com."
}

main "$@"
