#!/usr/bin/env bash
# Publishes the .deb to a local apt repository on this machine, so that
# "sudo apt install termi-theme -y" works. Run with sudo.
#   sudo ./setup-repo.sh            create or update the repository
#   sudo ./setup-repo.sh --remove   delete the repository
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"

repo=/opt/termi-theme-repo
list=/etc/apt/sources.list.d/termi-theme.list

((EUID == 0)) || { echo "Run this with sudo: sudo $0" >&2; exit 1; }

if [[ ${1:-} == --remove ]]; then
    rm -rf "$repo" "$list"
    echo "Local repository removed. Uninstall the tool with: sudo apt remove termi-theme"
    exit 0
fi

command -v apt-ftparchive >/dev/null || {
    echo "apt-ftparchive is missing. Install it with: sudo apt install apt-utils" >&2; exit 1; }

version=$(sed -n 's/^VERSION = "\(.*\)"/\1/p' termi_theme.py)
deb="dist/termi-theme_${version}_all.deb"
[[ -f $deb ]] || { echo "Missing $deb. Run ./build-deb.sh first." >&2; exit 1; }

install -d -m755 "$repo"
rm -f "$repo"/*.deb
install -m644 "$deb" "$repo/"
(cd "$repo" && apt-ftparchive packages . > Packages && chmod 644 Packages)

# trusted=yes skips signature checks for this root-owned local folder only.
echo "deb [trusted=yes] file:$repo ./" > "$list"
chmod 644 "$list"

# Refresh only this repository, not every source on the system.
apt-get update -o Dir::Etc::sourcelist="$list" \
    -o Dir::Etc::sourceparts=/dev/null -o APT::Get::List-Cleanup=0
echo
echo "Ready. Now run: sudo apt install termi-theme -y"
