#!/usr/bin/env python3
"""Check this repo's apt sources and packages against an Ubuntu release.

Read-only: downloads Release and Packages index files over HTTPS and
changes nothing on the system, so it can run from any machine.

What it checks:
  * Every PPA in packages.conf and every PPA or third-party apt repo used by
    install-main.sh and the install-*.sh modules: does it publish the
    target series?
  * Every apt package named in packages.conf, plus every package on an
    `apt install` / `apt-get install` line in install-*.sh: is it in the
    Ubuntu archive or in one of the reachable repos, and is it only a
    transitional/dummy package?

Inputs:  the repo checkout (packages.conf and install-*.sh), the network.
Output:  a plain-text report on stdout.
Exit:    0 nothing to fix, 1 problems found, 2 could not complete the check.

Usage:
  contrib/check-resolute.py check [--series resolute] [--arch amd64]
"""

from __future__ import annotations

import argparse
import gzip
import lzma
import re
import subprocess
import sys
import time
import urllib.error
import urllib.request
from dataclasses import dataclass, field
from pathlib import Path

REPO_DIR = Path(__file__).resolve().parent.parent
UBUNTU_ARCHIVE = "http://archive.ubuntu.com/ubuntu"
UBUNTU_COMPONENTS = ("main", "restricted", "universe", "multiverse")
HTTP_TIMEOUT = 60
HTTP_RETRIES = 3
USER_AGENT = "xubuntu-desktop-setup-checker"

# Arrays in packages.conf that hold apt package names.
APT_ARRAYS = ("APT_PACKAGES", "PHP_PACKAGES")

# Packages installed from outside packages.conf by install-main.sh itself.
MAIN_EXTRA_PACKAGES = (
    "webp-pixbuf-loader", "libdvd-pkg", "libdvdread7",
    "ttf-mscorefonts-installer",
)

# Third-party (non-PPA) apt repos used by the scripts, other than the base
# Ubuntu archive. "{series}" is replaced with the target series. A suite of
# "./" means a flat repo whose Release file sits at the base URL.
THIRD_PARTY_REPOS = (
    ("install-main.sh: yarn", "https://dl.yarnpkg.com/debian", "stable",
     ("main",)),
    ("install-main.sh: onedrive (current 22.04 path)",
     "https://download.opensuse.org/repositories/home:/npreining:/"
     "debian-ubuntu-onedrive/Ubuntu_22.04", "./", ()),
    ("install-main.sh: onedrive (26.04 path)",
     "https://download.opensuse.org/repositories/home:/npreining:/"
     "debian-ubuntu-onedrive/xUbuntu_26.04", "./", ()),
    ("install-main.sh: systray-x (current 20.04 path)",
     "https://download.opensuse.org/repositories/home:/Ximi1970:/Mozilla:/"
     "Add-ons/xUbuntu_20.04", "./", ()),
    ("install-main.sh: systray-x (26.04 path)",
     "https://download.opensuse.org/repositories/home:/Ximi1970:/Mozilla:/"
     "Add-ons/xUbuntu_26.04", "./", ()),
    ("install-main.sh: spotify", "http://repository.spotify.com", "stable",
     ("non-free",)),
    ("install-main.sh: canonical partner", "http://archive.canonical.com/ubuntu",
     "{series}", ("partner",)),
    ("install-firefox.sh: mozilla", "https://packages.mozilla.org/apt",
     "mozilla", ("main",)),
    ("install-git.sh: shiftkey github-desktop",
     "https://mirror.mwt.me/shiftkey-desktop/deb", "any", ("main",)),
    ("install-claude-desktop.sh: claude-desktop",
     "https://downloads.claude.ai/claude-desktop/apt/stable", "stable",
     ("main",)),
    ("install-docker.sh: docker", "https://download.docker.com/linux/ubuntu",
     "{series}", ("stable",)),
    ("install-winehq.sh: winehq", "https://dl.winehq.org/wine-builds/ubuntu",
     "{series}", ("main",)),
    ("install-yppa-manager.sh: y-ppa-manager",
     "https://ppa.ubuntubudgie.net/webupd8/y-ppa-manager/ubuntu", "{series}",
     ("main",)),
    ("install-zulu-jdk.sh: azul zulu", "https://repos.azul.com/zulu/deb",
     "stable", ("main",)),
    ("install-webmin.sh: webmin",
     "https://download.webmin.com/download/newkey/repository", "stable",
     ("contrib",)),
)

# PPAs added outside packages.conf.
EXTRA_PPAS = (
    ("install-git.sh", "ppa:git-core/ppa"),
    ("install-applauncher.sh", "ppa:appimagelauncher-team/stable"),
)

INSTALL_LINE_RE = re.compile(r"\bapt(?:-get)?\s+install\b(.*)")


class FetchError(Exception):
    """A download failed for a reason other than 404."""


@dataclass
class PackageInfo:
    """What one index says about a package name."""

    source: str
    transitional: bool
    virtual: bool = False


@dataclass
class Report:
    """Accumulated findings."""

    repo_lines: list[str] = field(default_factory=list)
    missing: list[str] = field(default_factory=list)
    transitional: list[str] = field(default_factory=list)
    virtual_only: list[str] = field(default_factory=list)
    found: list[str] = field(default_factory=list)
    errors: list[str] = field(default_factory=list)


def fetch(url: str) -> bytes | None:
    """Download url. Return None on 404, raise FetchError on other failure.

    Retries timeouts, connection errors and 5xx responses a bounded number
    of times with backoff.
    """
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    last_error: Exception | None = None
    for attempt in range(HTTP_RETRIES):
        try:
            with urllib.request.urlopen(request, timeout=HTTP_TIMEOUT) as resp:
                return resp.read()
        except urllib.error.HTTPError as exc:
            if exc.code in (403, 404, 410):
                return None
            if exc.code < 500:
                raise FetchError(f"{url}: HTTP {exc.code}") from exc
            last_error = exc
        except (urllib.error.URLError, TimeoutError, ConnectionError) as exc:
            last_error = exc
        time.sleep(2 ** attempt)
    raise FetchError(f"{url}: {last_error}")


def decompress(url: str, data: bytes) -> str:
    """Decompress a Packages index according to its file extension."""
    if url.endswith(".xz"):
        data = lzma.decompress(data)
    elif url.endswith(".gz"):
        data = gzip.decompress(data)
    return data.decode("utf-8", errors="replace")


def fetch_packages_index(base: str) -> str | None:
    """Fetch base/Packages(.xz|.gz) for a dist component or flat repo."""
    for suffix in ("Packages.xz", "Packages.gz", "Packages"):
        url = f"{base}/{suffix}"
        data = fetch(url)
        if data is not None:
            return decompress(url, data)
    return None


def parse_packages(text: str, source: str,
                   index: dict[str, list[PackageInfo]]) -> None:
    """Add every Package (and Provides name) in a Packages file to index."""
    for stanza in text.split("\n\n"):
        name = provides = section = description = ""
        for line in stanza.splitlines():
            if line.startswith("Package:"):
                name = line.split(":", 1)[1].strip()
            elif line.startswith("Provides:"):
                provides = line.split(":", 1)[1]
            elif line.startswith("Section:"):
                section = line.split(":", 1)[1].strip()
            elif line.startswith("Description:"):
                description = line.split(":", 1)[1].strip().lower()
        if not name:
            continue
        transitional = (section.endswith("oldlibs")
                        or "transitional" in description
                        or "dummy package" in description)
        index.setdefault(name, []).append(PackageInfo(source, transitional))
        for item in provides.split(","):
            virtual = item.strip().split(" ")[0]
            if virtual:
                index.setdefault(virtual, []).append(
                    PackageInfo(f"{source} via {name}", False, True))


def dist_has_release(base: str, suite: str) -> bool:
    """Return True if the repo publishes the given suite."""
    if suite == "./":
        urls = (f"{base}/Release", f"{base}/InRelease")
    else:
        urls = (f"{base}/dists/{suite}/InRelease",
                f"{base}/dists/{suite}/Release")
    return any(fetch(url) is not None for url in urls)


def load_index_for_repo(base: str, suite: str, components: tuple[str, ...],
                        arch: str, label: str,
                        index: dict[str, list[PackageInfo]]) -> None:
    """Fetch and parse every Packages file of one repo into index."""
    if suite == "./":
        text = fetch_packages_index(base)
        if text:
            parse_packages(text, label, index)
        return
    for component in components:
        for sub in (f"binary-{arch}", "binary-all"):
            text = fetch_packages_index(
                f"{base}/dists/{suite}/{component}/{sub}")
            if text:
                parse_packages(text, label, index)


def ppa_base(ppa: str) -> str:
    """Map ppa:owner/name to its archive URL."""
    owner, name = ppa.removeprefix("ppa:").split("/", 1)
    return f"https://ppa.launchpadcontent.net/{owner}/{name}/ubuntu"


def read_conf_array(name: str) -> list[str]:
    """Return a bash array from packages.conf by sourcing it in bash."""
    script = f'source "$1"; printf "%s\\n" "${{{name}[@]}}"'
    result = subprocess.run(
        ["bash", "-c", script, "bash", str(REPO_DIR / "packages.conf")],
        check=True, capture_output=True, text=True)
    return [line for line in result.stdout.splitlines() if line]


def module_packages() -> list[tuple[str, str]]:
    """Return (script, package) for every apt install line in install-*.sh.

    Options, local .deb paths and shell expansions are skipped: only plain
    package names are checked.
    """
    found: list[tuple[str, str]] = []
    for script in sorted(REPO_DIR.glob("install-*.sh")):
        if script.name == "install-main.sh":
            continue
        for line in script.read_text(encoding="utf-8").splitlines():
            if line.lstrip().startswith("#"):
                continue
            match = INSTALL_LINE_RE.search(line)
            if not match:
                continue
            rest = re.split(r"[;|&)#]", match.group(1))[0]
            for token in rest.split():
                if (token.startswith("-") or "$" in token or "/" in token
                        or '"' in token or "'" in token or token == "\\"):
                    continue
                found.append((script.name, token))
    return found


def check_repo(report: Report, index: dict[str, list[PackageInfo]],
               display: str, base: str, suite: str,
               components: tuple[str, ...], arch: str, label: str) -> None:
    """Check one PPA or third-party repo and load its packages into index.

    A repo that cannot be reached is reported as UNREACHABLE instead of
    aborting the whole run; its packages will then show as not found.
    """
    try:
        if not dist_has_release(base, suite):
            report.repo_lines.append(
                f"  MISSING      {display}: no {suite} Release file")
            return
        before = sum(len(infos) for infos in index.values())
        load_index_for_repo(base, suite, components, arch, label, index)
        loaded = sum(len(infos) for infos in index.values()) - before
    except FetchError as exc:
        report.repo_lines.append(f"  UNREACHABLE  {display}: {exc}")
        return
    if loaded == 0:
        report.repo_lines.append(
            f"  EMPTY        {display}: {suite} published, but no packages")
    else:
        report.repo_lines.append(f"  OK           {display}")


def check(series: str, arch: str) -> int:
    """Run all checks and print the report. Return the exit code."""
    report = Report()
    index: dict[str, list[PackageInfo]] = {}

    print(f"Checking against Ubuntu {series} ({arch})...", file=sys.stderr)

    # Base archive.
    for suite in (series, f"{series}-updates"):
        if not dist_has_release(UBUNTU_ARCHIVE, suite):
            if suite == series:
                report.errors.append(f"Ubuntu archive has no '{series}' suite")
            continue
        load_index_for_repo(UBUNTU_ARCHIVE, suite, UBUNTU_COMPONENTS, arch,
                            f"ubuntu {suite}", index)

    # PPAs.
    ppas = [("packages.conf", ppa) for ppa in read_conf_array("PPAS")]
    ppas += list(EXTRA_PPAS)
    for origin, ppa in ppas:
        check_repo(report, index, f"{ppa}  ({origin})", ppa_base(ppa),
                   series, ("main",), arch, ppa)

    # Third-party repos.
    for label, base, suite, components in THIRD_PARTY_REPOS:
        suite = suite.format(series=series)
        check_repo(report, index, f"{label}  [{suite}]", base, suite,
                   components, arch, label)

    # Packages.
    wanted: list[tuple[str, str]] = []
    for array in APT_ARRAYS:
        wanted += [(f"packages.conf {array}", pkg)
                   for pkg in read_conf_array(array)]
    wanted += [("install-main.sh", pkg) for pkg in MAIN_EXTRA_PACKAGES]
    wanted += module_packages()

    seen: set[tuple[str, str]] = set()
    for origin, pkg in wanted:
        if (origin, pkg) in seen:
            continue
        seen.add((origin, pkg))
        infos = index.get(pkg)
        if not infos:
            report.missing.append(f"  {pkg}  ({origin})")
            continue
        direct = [i for i in infos if not i.virtual]
        real = [i for i in direct if not i.transitional]
        sources = ", ".join(sorted({i.source for i in infos}))
        if not direct:
            report.virtual_only.append(
                f"  {pkg}  ({origin}) - only provided by: {sources}")
        elif not real:
            report.transitional.append(
                f"  {pkg}  ({origin}) - transitional/dummy in: {sources}")
        else:
            report.found.append(f"  {pkg}  ({origin}) - {sources}")

    print(f"=== Repositories ({series}) ===")
    print("\n".join(report.repo_lines))
    print(f"\n=== Packages not found ({len(report.missing)}) ===")
    print("\n".join(report.missing) or "  none")
    print(f"\n=== Transitional or dummy packages ({len(report.transitional)}) ===")
    print("\n".join(report.transitional) or "  none")
    print(f"\n=== Only provided under another name ({len(report.virtual_only)}) ===")
    print("\n".join(report.virtual_only) or "  none")
    print(f"\n=== Packages found ({len(report.found)}) ===")
    print("\n".join(report.found) or "  none")
    if report.errors:
        print("\n=== Errors ===")
        print("\n".join(f"  {e}" for e in report.errors))
        return 2

    repo_missing = any(("MISSING" in line or "UNREACHABLE" in line
                        or "EMPTY" in line)
                       for line in report.repo_lines)
    return 1 if (repo_missing or report.missing or report.transitional
                 or report.virtual_only) else 0


def main() -> int:
    """Parse arguments and run the requested command."""
    parser = argparse.ArgumentParser(
        description="Check this repo's apt repos and packages against an "
                    "Ubuntu release. Read-only.")
    sub = parser.add_subparsers(dest="command")
    check_parser = sub.add_parser("check", help="run the check")
    check_parser.add_argument("-s", "--series", default="resolute",
                              help="Ubuntu series codename (default: resolute)")
    check_parser.add_argument("-a", "--arch", default="amd64",
                              help="architecture (default: amd64)")
    args = parser.parse_args()

    if args.command != "check":
        parser.print_help()
        return 0
    if not re.fullmatch(r"[a-z]+", args.series):
        parser.error("--series must be a lowercase codename, e.g. resolute")
    if not re.fullmatch(r"[a-z0-9]+", args.arch):
        parser.error("--arch must be a Debian architecture, e.g. amd64")

    try:
        return check(args.series, args.arch)
    except FetchError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
