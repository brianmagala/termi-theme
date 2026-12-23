#!/usr/bin/env bash
# Builds dist/termi-theme_<version>_all.deb (no root needed)
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"

version=$(sed -n 's/^VERSION = "\(.*\)"/\1/p' termi_theme.py)
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
chmod 755 "$root"

install -Dm755 termi-theme "$root/usr/bin/termi-theme"
install -Dm755 termi_theme.py "$root/usr/lib/termi-theme/termi_theme.py"
install -Dm644 README.md "$root/usr/share/doc/termi-theme/README.md"
install -d "$root/DEBIAN"
cat > "$root/DEBIAN/control" <<CONTROL
Package: termi-theme
Version: $version
Section: utils
Priority: optional
Architecture: all
Depends: python3, bash
Maintainer: ${DEB_MAINTAINER:-TermiTheme <termi-theme@localhost>}
Description: Hacker-style color themes for your terminal
 Applies color themes such as matrix, ghost and bloodmoon to QTerminal and
 GNOME Terminal, with one-command reset and a matrix rain effect.
CONTROL

mkdir -p dist
dpkg-deb --root-owner-group --build "$root" "dist/termi-theme_${version}_all.deb"
