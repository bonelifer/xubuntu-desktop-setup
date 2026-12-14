# Script reference

One-line description of every script in the repo. Descriptions are pulled from each script's own header comment — if a script's behavior changes, update the header there rather than here.

## Orchestrators

| Script | What it does |
|--------|---------------|
| `install-main.sh` | Orchestrates full system setup: apt repos, packages from `packages.conf`, core `install-*.sh` modules, and optional `--with-<name>` modules. `--list` (menu) and `--only <names>` run just the chosen optional modules. Continues after a failure and lists what failed at the end. Saves each run's output to `logs/` |
| `perform_backup.sh` | Runs all backup steps, theme detection, and package inventory |
| `perform_restore.sh` | Runs every restore-capable `backup-restore-*.sh` script in restore mode. Run directly, or last from `install-main.sh --with-restore`. Exits 1 if any step failed |

## Install scripts

| Script | What it does |
|--------|---------------|
| `install-add-sudoers-no-password.sh` | Adds the current user to sudoers for password-less `sudo` |
| `install-adjust-important-folders.sh` | Updates `user-dirs.dirs` to configure default XDG user directories |
| `install-and-activate-filebot-license.sh` | Installs FileBot from its official apt repo and activates a FileBot license using a provided license file |
| `install-angryipscanner.sh` | Downloads and installs the latest Angry IP Scanner `.deb` release |
| `install-apart-gtk.sh` | Downloads and installs the apart-gtk package from a GitHub release |
| `install-applauncher.sh` | Installs AppImageLauncher (and `ail-cli`) from the latest GitHub release `.deb` |
| `install-apt-select-mirror.sh` | Speed-tests Launchpad's up-to-date mirrors for a country (default US) and sets the fastest as the main archive in `ubuntu.sources`; `-n/--dry-run`, `-c/--country` |
| `install-atuin.sh` | Installs Atuin (shell history sync/search) via its official installer |
| `install-chatgpt.sh` | Installs the ChatGPT desktop app from OpenAI's official `.deb` |
| `install-chromium.sh` | Optional (`--with-chromium`): installs Chromium as a native `.deb` from the xtradeb PPA, allows only Chromium from that PPA, blocks Ubuntu's snap package, and removes the Chromium snap if present |
| `install-claude-code.sh` | Installs the Claude Code CLI via Anthropic's official installer |
| `install-claude-desktop.sh` | Installs Claude Desktop via Anthropic's official apt repo |
| `install-communications.sh` | Installs Zoom and Discord via direct `.deb` download |
| `install-dev-tools.sh` | Installs the npm and pipx development tools: Codex CLI, Playwright with Chromium, and the marm-memory MCP server |
| `install-docker.sh` | Installs Docker CE from Docker's apt repo, plus a NetworkManager script that starts containers whose address was not up yet at boot |
| `install-drill-search.sh` | Installs and integrates the Drill Search AppImage with AppImageLauncher |
| `install-firefox.sh` | Switches Firefox from the Ubuntu snap to Mozilla's official apt package |
| `install-git-credential-manager.sh` | Installs Git Credential Manager on Linux |
| `install-git.sh` | Configures Git identity and installs GitHub Desktop |
| `install-mergerfs.sh` | Downloads and installs mergerfs from GitHub |
| `install-mouse-pointer-settings.sh` | Manages dconf mouse/pointer settings for a ThinkPad laptop (dump/load) |
| `install-ppas.sh` | Optional (`--with-ppas`): adds the PPAs from `packages.conf`, installs `PPA_PACKAGES`, upgrades to the PPA builds, and installs Gotify Tray with `pipx` |
| `install-starship.sh` | Installs the Starship terminal prompt for Bash |
| `install-trashy.sh` | Builds and installs the trashy project (safe `rm` replacement) |
| `install-tweaks.sh` | Installs ThinkPad system tweaks (nano as editor, Ghostwriter for Markdown files, ConTeXt file index for PDF export, xfce4-screensaver lock off, Apport removal, TLP with 75%–80% battery charge thresholds, hourly fstrim, touchpad off with an external mouse, TrackPoint off via a udev rule). Swap is left to `utilities/swap-partition.sh` |
| `install-usb-audio-select.sh` | Automatically selects USB sound devices (third-party script, © Stephen Ostermiller) |
| `install-us-locale.sh` | Makes US English (`en_US.UTF-8`) the default and only locale: purges the language packs that add others, rebuilds the locales, and checks the result; `-n/--dry-run` |
| `install-vboxmanage-nopasswd.sh` | Grants passwordless sudo for `/usr/bin/vboxmanage` |
| `install-vcron.sh` | Installs Zeit CRONTAB (vcron) |
| `install-virtual-machines.sh` | Installs and configures virtualization tools (QEMU, etc.) |
| `install-webapp-manager.sh` | Installs Web App Manager from Linux Mint's apt repo, pinned so that nothing else from that repo can be installed |
| `install-webmin.sh` | Installs Webmin via its official installer script |
| `install-winehq.sh` | Installs WineHQ and Winetricks |
| `install-zulu-jdk.sh` | Installs Zulu JDK (current LTS) on Ubuntu |

## Uninstall scripts

| Script | What it does |
|--------|---------------|
| `uninstall-zulu-jdk.sh` | Keeps only the latest LTS Zulu JDK, installing it if missing and purging all other installed versions |

## Backup / restore scripts

| Script | What it does |
|--------|---------------|
| `backup-crontab.sh` | Backs up user and system crontab entries (backup-only, not auto-restored) |
| `backup-fstab.sh` | Backs up `/etc/fstab` (backup-only, not auto-restored) |
| `backup-restore-autostart.sh` | Backs up user and system autostart entries; restores only the user ones |
| `backup-restore-cherrytree.sh` | Backs up/restores all Desktop CherryTree `.ctb` databases |
| `backup-restore-configs-manager.sh` | Generic config backup/restore engine; also creates an APT selection list for personal review |
| `backup-restore-configs_paths.sh` | Manifest of config file/directory paths for the generic backup/restore engine |
| `backup-restore-fonts.sh` | Backs up/restores hand-installed font files |
| `backup-restore-homelab.sh` | Backs up/restores `~/homelab` (Docker Compose projects and data), saving live SQLite databases safely. Restore stops if its containers are running |
| `backup-restore-keepassxc.sh` | Backs up/restores the last active KeePassXC database, falling back to all Desktop `.kdbx` files |
| `backup-restore-personal-data.sh` | Backs up/restores selected home directories through the separate `personal-data/` root |
| `backup-restore-plank.sh` | Dumps/restores Plank dock settings, including icon order, via dconf. The icons and themes are in `backup-restore-configs_paths.sh` |
| `backup-restore-trackpoint_touchpad_sensitivity.sh` | Dumps/restores touchpad, TrackPoint, and mouse peripheral settings via dconf |
| `backup-wifi.sh` | Backs up saved WiFi network names and PSKs from NetworkManager (backup-only, not auto-restored) |

## Theme scripts

| Script | What it does |
|--------|---------------|
| `detect-theme.sh` | Detects the current Xfce theme/style during full backup and saves a snapshot |
| `apply-theme.sh` | Replays the saved theme after a full restore |

## Inventory & sync

| Script | What it does |
|--------|---------------|
| `package_inventory.sh` | Inventories apt/snap/flatpak/pip/npm packages during full backup, splitting APT into user, system/base, and dependency groups |
| `sync-backup.sh` | Syncs an array of directories from a source drive to a destination drive via rsync |

## Shared library

| Script | What it does |
|--------|---------------|
| `lib/common.sh` | Shared logging/error-handling helpers, sourced by other scripts |
| `lib/install-steps.sh` | Step runner for `install-main.sh`: records failed steps, retries package lists one package at a time, repairs apt, and prints the failure summary |
| `lib/run-log.sh` | Saves a script run's output to `logs/` while still showing it on screen |

## utilities/

Run by hand when needed; never run by `install-main.sh`.

| Script | What it does |
|--------|---------------|
| `utilities/set-wifi-ip.sh` | Sets the static address `192.168.1.80` on the active Wi-Fi connection (`-s`) or returns it to DHCP (`-d`). Refuses if the address is in use or the network is not `192.168.1.0/24`, and restores the previous settings if the router cannot be reached |
| `utilities/setup-home-wifi.sh` | Sets up the home Wi-Fi again after a reinstall (`-a`; `-n` dry run). Run it while connected to `NAME` or `NAME-5G`: both networks get their own name, the address `192.168.1.80` and the current password, and `NAME-5G` is preferred. Also repairs an invalid netplan file left by the installer, and restores the previous settings if the router cannot be reached |
| `utilities/swap-partition.sh` | Sets up a swap partition you name (`DEVICE`): formats it if needed, adds it to `/etc/fstab` by UUID, turns it on. Optional `-r` removes `/swap.img`, `-s N` sets `vm.swappiness` persistently; `-n` dry run. Refuses non-partitions and mounted devices, and asks before erasing a filesystem |

## contrib/

| Script | What it does |
|--------|---------------|
| `contrib/check-resolute.py` | Read-only check that every PPA, apt repo and apt package the scripts use exists for Ubuntu 26.04 (`check`; `--series` for another release) |
| `contrib/filelist.sh` | Lists repo-root directories and backup/restore-named files |
| `contrib/other-file-list.sh` | Lists repo-root directories and non-backup/restore-named files |
| `contrib/output.sh` | Lists repo-root directories and files, unfiltered |
| `contrib/unused-ppas.conf.bak` | PPAs removed from `packages.conf`, kept for reference; no script reads it |
