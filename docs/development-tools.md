# Development tools

The development tools this setup uses, what they are for, and where each one is installed from. General desktop apps are not listed.

The lists in `packages.conf` and the `install-*.sh` scripts decide what is actually installed. When a development tool is added or removed there, update this page too.

## Languages and runtimes

| Tool | Used for | Installed by |
|------|----------|--------------|
| PHP 8.5 and extensions | phpBB and phpBB extensions | `PHP_PACKAGES`; SQLite support is in `DEV_PACKAGES` |
| Composer | PHP packages | `DEV_PACKAGES` |
| Python 3 with `pip` and `venv` | Scripts and Python tools | `APT_PACKAGES` |
| pipx | Python command-line apps, each in its own environment | `DEV_PACKAGES` |
| Node.js and npm | JavaScript tools | `install-dev-tools.sh`, from the NodeSource repo |
| Yarn | JavaScript packages | `APT_PACKAGES`, from the Yarn repo |
| Rust (`rustup`, `cargo`) | Building Starship and topgrade | `install-starship.sh`; Ubuntu's `cargo` is in `APT_PACKAGES` |
| Go | Go programs | `SNAP_CLASSIC_PACKAGES` |
| Zulu JDK 25 | Java programs | `install-zulu-jdk.sh` |
| Ruby, R, Vala | Programs in those languages | `APT_PACKAGES` |

## Build tools

| Tool | Used for | Installed by |
|------|----------|--------------|
| `build-essential`, `g++`, `gfortran`, `gobjc` | Compiling C, C++, Fortran and Objective-C | `APT_PACKAGES` |
| Autoconf, Automake, Libtool, Bison, `pkgconf` | Building projects that use `configure` and `make` | `APT_PACKAGES` |
| Meson, Ninja | Building projects that use Meson | `APT_PACKAGES` |
| `lib*-dev` packages | Headers for building against common libraries | `APT_PACKAGES` |

## Git and GitHub

| Tool | Used for | Installed by |
|------|----------|--------------|
| Git | Version control | `install-git.sh`, which also sets the name and email |
| GitHub Desktop | Git and GitHub with a window | `install-git.sh` |
| Git Credential Manager | Signing in to Git hosts | `install-git-credential-manager.sh` |
| git-crypt | Encrypting files in a repo | `DEV_PACKAGES` |
| GitFiend | Viewing Git history | `FLATPAK_PACKAGES` |
| Commit | Writing commit messages | `FLATPAK_PACKAGES` |

## Testing and code checks

| Tool | Used for | Installed by |
|------|----------|--------------|
| ShellCheck | Checking Bash scripts; also run by this repo's CI | `DEV_PACKAGES` |
| flake8 | Checking Python style | `DEV_PACKAGES` |
| pytest | Python tests | `DEV_PACKAGES` |
| Playwright with Chromium | Browser tests and screenshots | `install-dev-tools.sh` |

## Documentation and translation

| Tool | Used for | Installed by |
|------|----------|--------------|
| Hugo | Building the phpBB docs site | `DEV_PACKAGES` |
| Sphinx | Building the phpBB developer docs | `DEV_PACKAGES` |
| `xsltproc` | Converting DocBook XML | `DEV_PACKAGES` |
| gettext | Translation catalogs (`.po` files) | `APT_PACKAGES` |
| itstool, `python3-polib` | Moving text between the docs and translation catalogs | `DEV_PACKAGES` |
| `python3-toml` | Reading TOML files in Python scripts | `DEV_PACKAGES` |

## AI tools

| Tool | Used for | Installed by |
|------|----------|--------------|
| Claude Code | Claude in the terminal | `install-claude-code.sh` |
| Claude Desktop | Claude desktop app | `install-claude-desktop.sh` |
| Codex CLI | OpenAI's coding agent; run `codex login` once to sign in | `install-dev-tools.sh` |
| ChatGPT | ChatGPT desktop app | `install-chatgpt.sh` |
| marm-memory | Memory shared between AI sessions (MCP server) | `install-dev-tools.sh` |

## Databases

| Tool | Used for | Installed by |
|------|----------|--------------|
| SQLite (`sqlite3`) | Database files, including phpBB test boards | `APT_PACKAGES` |
| DB Browser for SQLite | Viewing and editing SQLite files | `APT_PACKAGES` |
| SQuirreL SQL Client | Connecting to other databases | `FLATPAK_PACKAGES` |

## Containers and virtual machines

| Tool | Used for | Installed by |
|------|----------|--------------|
| Docker with Compose | Containers | `install-docker.sh` |
| QEMU/KVM with virt-manager, GNOME Boxes | Virtual machines | `install-virtual-machines.sh` |
| VirtualBox | Virtual machines | `install-virtual-machines.sh` |

## Editors and utilities

| Tool | Used for | Installed by |
|------|----------|--------------|
| Visual Studio Code | Code editor | `SNAP_CLASSIC_PACKAGES` |
| Pluma, Notepad Next | Text editors | `APT_PACKAGES`, `FLATPAK_PACKAGES` |
| nano | Terminal editor and the default for `crontab` | `APT_PACKAGES` |
| ripgrep (`rg`) | Searching code | `DEV_PACKAGES` |
| jq | Reading JSON in scripts | `APT_PACKAGES` |
| curl, wget | Downloads and API requests | `APT_PACKAGES` |
| FileZilla, PuTTY, EasySSH | File transfer and SSH connections | `APT_PACKAGES`; EasySSH is in `FLATPAK_PACKAGES` |
| Ubuntu Make | Installing other development tools | `SNAP_CLASSIC_PACKAGES` |

## Not installed by the scripts

| Tool | Used for | How to get it |
|------|----------|---------------|
| GitHub CLI (`gh`) | Pull requests, issues and the GitHub API | `sudo apt install gh`, then `gh auth login` |
