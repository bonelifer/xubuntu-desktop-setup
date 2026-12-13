# xubuntu-desktop-setup

Personal provisioning toolkit for a Xubuntu/XFCE desktop: install software, then back up and restore configuration around a reinstall.

## Requirements

- Xubuntu/Ubuntu 26.04 only: the `install-*.sh` scripts stop with an error on any other release. The backup scripts are not limited, so they can run on the old system before a reinstall.
- `bash`, `sudo`

## Install

```bash
./install-main.sh                      # core modules only
./install-main.sh --with-webmin        # core + one optional module
./install-main.sh --with-webmin --with-mergerfs
./install-main.sh --list               # choose optional modules from a menu, run only those
./install-main.sh --only chromium,webmin  # run only these optional modules
```

`install-main.sh` is a thin orchestrator — it installs apt packages/snaps/flatpaks from `packages.conf`, then runs each core `install-*.sh` module. Optional modules (hardware-specific, security-sensitive, or dependent on external files) only run when explicitly requested:

| Flag | Script | What it does |
|------|--------|---------------|
| `--with-webmin` | `install-webmin.sh` | Installs Webmin via its official installer script (own apt repo/key) |
| `--with-mergerfs` | `install-mergerfs.sh` | Downloads and installs mergerfs from GitHub |
| `--with-sudoers-nopasswd` | `install-add-sudoers-no-password.sh` | Adds the current user to sudoers for password-less `sudo` |
| `--with-vboxmanage-nopasswd` | `install-vboxmanage-nopasswd.sh` | Grants the sudo group passwordless sudo for `vboxmanage`, so VirtualBox VMs can be managed without a password prompt |
| `--with-xdg-user-dirs` | `install-adjust-important-folders.sh` | Configures default XDG user directories (`user-dirs.dirs`) |
| `--with-filebot-license` | `install-and-activate-filebot-license.sh` | Installs FileBot from its official apt repo and activates a license from a provided license file |
| `--with-apt-mirror` | `install-apt-select-mirror.sh` | Speed-tests the up-to-date US mirrors from Launchpad and points `ubuntu.sources` at the fastest (`--dry-run` to only show the ranking) |
| `--with-ppas` | `install-ppas.sh` | Adds the PPAs in `packages.conf`, installs the packages only they provide, upgrades Ubuntu packages to the newer PPA builds, and installs Gotify Tray with `pipx`. The core install uses no PPAs |
| `--with-chromium` | `install-chromium.sh` | Installs Chromium as a native `.deb` from the unofficial xtradeb PPA instead of the Ubuntu snap; nothing else from that PPA can be installed |
| `--with-restore` | `perform_restore.sh` | Restores user data and configs from the backup as the last step, after everything is installed. No install script restores data otherwise |

### Optional modules on their own

`-l`/`--list` and `-o`/`--only` run the chosen optional modules and skip the rest of the install: no system upgrade, core packages, snaps, flatpaks or core modules. `--list` shows a menu to tick them in, then asks for confirmation. `--only` takes the names from the table above without `--with-`, separated by commas.

- They run in a fixed order, whatever order you pick them in: the download mirror first, the passwordless `sudo` options last.
- `ppas` still upgrades the whole system, because that is how it moves packages to their PPA builds.
- `restore` is not offered, because it restores every backed-up setting at once. Run `./perform_restore.sh` for that.
- Neither can be combined with `--with-<name>`, which adds to a full install.

### When something fails

A package, repository or module that fails does not stop the install. The rest continues (including `--with-restore`), and the failures are listed at the end with exit status 1. Retry those items on their own instead of running the whole install again.

- If a package list cannot be installed in one go, its packages are tried one at a time.
- If a failed step added an apt repository that breaks `apt update`, its file is renamed to `*.disabled`.
- If a newly added package cannot be configured and blocks apt, it is removed.

Each run's output is saved to `logs/install-<date>_<time>.log`, readable only by you. Old logs are not deleted automatically. Check a log before sharing it: it can contain usernames, paths and anything you typed at a visible prompt.

The install stops early only for problems that would break every later step: the wrong Ubuntu release, no `sudo`, `curl` or `rsync` not installable, or an apt/dpkg state that cannot be repaired.

## Backup / restore

```bash
./perform_backup.sh     # back up everything, before a reinstall
./perform_restore.sh    # restore everything, on the new install
```

`perform_backup.sh` also creates `backup/installed_packages.txt` as a personal
APT package-selection reference. It is not used by automatic restore and is not
an install-ready package list.

Most application config is backed up generically via `backup-restore-configs-manager.sh`, driven by the path list in `backup-restore-configs_paths.sh` — add a new app there instead of writing a dedicated script. A handful of scripts stay standalone because they need real logic (dconf dumps, gsettings, a dynamically-resolved path, or a live command's output instead of a file) — see the header comments in `perform_backup.sh` and `perform_restore.sh` for the current list.

Config and font backups never remove files you have deleted since the last backup, so a restore brings those back. Delete them from `backup/` yourself if you do not want that. Autostart entries are the exception: their backup always matches the current list.

Cache folders that apps rebuild are skipped in both directions. The list is `cache_folders` in `backup-restore-configs_paths.sh`.

Google Drive needs a new sign-in after a restore, because its credentials are not backed up. With `--with-ppas` installed, create the `~/Google` folder, then run `google-drive-ocamlfuse -label GDrive -id <client-id> -secret <client-secret>` once. See its [authorization page](https://github.com/astrada/google-drive-ocamlfuse/wiki/Authorization) for how to get those.

`backup-crontab.sh` and `backup-fstab.sh` are backup-only by design: restoring an old crontab or fstab over a live one risks silently reverting changes made since the backup, so those are left to manual review rather than automatic restore.

## Configuration

`packages.conf` is the single source of truth for what gets installed — apt packages, PPAs, snaps, flatpaks, and the core/optional module lists. Add a new package there instead of editing `install-main.sh` directly. An empty list is skipped.

## Structure

- `install-*.sh` — one script per app/tool, called by `install-main.sh`
- `backup-restore-*.sh` — per-app backup/restore logic (standalone cases only)
- `lib/common.sh` — shared logging/error-handling helpers
- `lib/install-steps.sh` — runs the steps of `install-main.sh` and records failures
- `lib/run-log.sh` — saves the output of a script run to `logs/`
- `utilities/` — system utilities you run by hand when needed (e.g. `swap-partition.sh`); never run by `install-main.sh`
- `contrib/` — small utility scripts (repo file listings, a 26.04 repo/package checker, PPAs no longer used), not part of install/backup
- `backup/` — generated backup output (gitignored, kept via `.gitkeep`)
- `logs/` — logs of `install-main.sh` runs (gitignored, kept via `.gitkeep`)

See [docs/scripts.md](docs/scripts.md) for a one-line description of every script in the repo, and [docs/development-tools.md](docs/development-tools.md) for the development tools it installs.

## Acknowledgments

- Code review, bug fixes, and documentation assisted by [Claude](https://www.anthropic.com/claude).
- Ubuntu 26.04 install fixes assisted by [ChatGPT](https://chatgpt.com).

## TODO

Ideas not yet built, practical and speculative alike: [`docs/TODO.md`](docs/TODO.md).

## Contributing

Contributions are welcome!

- **Bug reports**: [Open an issue](https://github.com/bonelifer/xubuntu-desktop-setup/issues).
- **Everything else** (questions, feature requests, ideas, general discussion): [Use Discussions](https://github.com/bonelifer/xubuntu-desktop-setup/discussions).
- Pull requests are welcome for bug fixes or discussed features.

## License

This project is licensed under the **GNU General Public License v3.0**.

See [LICENSE](LICENSE) for more information.
