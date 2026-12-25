#!/usr/bin/env bash
# Builds dist/termi-theme_<version>_all.deb. No root needed.
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"

version=$(sed -n 's/^VERSION = "\(.*\)"/\1/p' termi_theme.py)
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
chmod 755 "$root"

# Completions come from the engine, so they always match its commands.
python3 termi_theme.py completion bash > completions/termi-theme.bash
python3 termi_theme.py completion zsh > completions/_termi-theme
python3 termi_theme.py completion fish > completions/termi-theme.fish

install -Dm755 termi-theme "$root/usr/bin/termi-theme"
install -Dm644 termi_theme.py "$root/usr/lib/termi-theme/termi_theme.py"
install -Dm644 termi_tui.py "$root/usr/lib/termi-theme/termi_tui.py"
install -Dm644 themes.json "$root/usr/share/termi-theme/themes.json"
install -Dm644 art.json "$root/usr/share/termi-theme/art.json"
install -Dm644 completions/termi-theme.bash "$root/usr/share/bash-completion/completions/termi-theme"
install -Dm644 completions/_termi-theme "$root/usr/share/zsh/vendor-completions/_termi-theme"
install -Dm644 completions/termi-theme.fish "$root/usr/share/fish/vendor_completions.d/termi-theme.fish"
install -d "$root/usr/share/man/man1" "$root/usr/share/doc/termi-theme"
gzip -9n < man/termi-theme.1 > "$root/usr/share/man/man1/termi-theme.1.gz"
chmod 644 "$root/usr/share/man/man1/termi-theme.1.gz"
install -m644 README.md "$root/usr/share/doc/termi-theme/README.md"
gzip -9n < CHANGELOG.md > "$root/usr/share/doc/termi-theme/changelog.gz"
chmod 644 "$root/usr/share/doc/termi-theme/changelog.gz"
cat > "$root/usr/share/doc/termi-theme/copyright" <<COPYRIGHT
Format: https://www.debian.org/doc/packaging-manuals/copyright-format/1.0/
Upstream-Name: termi-theme
Source: https://github.com/brianmagala/termi-theme

Files: *
Copyright: 2026 brianmagala
License: MIT

License: MIT
$(sed -n '5,$p' LICENSE | sed 's/^$/./; s/^/ /')
COPYRIGHT
chmod 644 "$root/usr/share/doc/termi-theme/copyright"

install -d "$root/DEBIAN"
size=$(du -sk --exclude=DEBIAN "$root" | cut -f1)
cat > "$root/DEBIAN/control" <<CONTROL
Package: termi-theme
Version: $version
Section: utils
Priority: optional
Architecture: all
Depends: python3 (>= 3.8)
Suggests: bash-completion
Installed-Size: $size
Maintainer: ${DEB_MAINTAINER:-brianmagala <254671138+brianmagala@users.noreply.github.com>}
Homepage: https://github.com/brianmagala/termi-theme
Description: hacker-grade color themes for your terminal
 Applies color themes such as matrix, ghost, bloodmoon, cyberpunk, amber,
 hackers-pub, prism, synthwave, ice, toxic, heist, blackout and aurora to
 QTerminal, GNOME Terminal, Kitty, Alacritty, Konsole and Xfce Terminal, and
 switches back with one command.
 .
 Comes with a live menu (moving \$ border, live previews), a boot screen for
 every theme, a playable snake, an optional hacker prompt for bash and zsh,
 day/night switching, your own themes and export to ten terminal formats.
 Needs no root and no network.
CONTROL
(cd "$root" && find usr -type f -print0 | sort -z | xargs -0 md5sum > DEBIAN/md5sums)
chmod 644 "$root/DEBIAN/control" "$root/DEBIAN/md5sums"

mkdir -p dist
dpkg-deb --root-owner-group -Zxz --build "$root" "dist/termi-theme_${version}_all.deb"
