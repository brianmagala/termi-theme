#!/usr/bin/env bash
# Builds every release file in dist/:
#   termi-theme_<version>_all.deb       Debian, Ubuntu, Kali and other apt systems
#   termi-theme_<version>_windows.zip   Windows (cmd and PowerShell)
#   termi-theme.json                     Scoop manifest pointing at the zip
#   SHA256SUMS                           checksums of the files above
#   SHA256SUMS.asc                       GPG signature, when a signing key is set
# Set GPG_KEY to a key id (or let gpg use its default key with GPG_KEY=default)
# to sign. Set GPG_PASSPHRASE for keys that have one.
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"

version=$(sed -n 's/^VERSION = "\(.*\)"/\1/p' termi_theme.py)
ps_version=$(sed -n "s/^\$Version = '\(.*\)'.*/\1/p" termi_theme.ps1 | tr -d '\r')
if [[ $version != "$ps_version" ]]; then
    echo "Version mismatch: termi_theme.py says $version, termi_theme.ps1 says $ps_version" >&2
    exit 1
fi
repo_url=https://github.com/brianmagala/termi-theme
deb=termi-theme_${version}_all.deb
zip=termi-theme_${version}_windows.zip

./build-deb.sh

# Windows files need CRLF line endings, whatever this checkout uses.
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
folder="$work/termi-theme"
mkdir -p "$folder"
for file in termi_theme.ps1 termi-theme.cmd; do
    sed 's/\r$//; s/$/\r/' "$file" > "$folder/$file"
done
cp themes.json art.json README.md LICENSE CHANGELOG.md "$folder/"
touch -d "@${SOURCE_DATE_EPOCH:-$(git log -1 --format=%ct 2>/dev/null || date +%s)}" "$folder"/*
rm -f "dist/$zip"
(cd "$work" && zip -qX -r "$OLDPWD/dist/$zip" termi-theme)

hash=$(sha256sum "dist/$zip" | cut -d' ' -f1)
cat > dist/termi-theme.json <<SCOOP
{
    "version": "$version",
    "description": "Hacker-grade color themes for Windows Terminal, cmd and PowerShell",
    "homepage": "$repo_url",
    "license": "MIT",
    "url": "$repo_url/releases/download/v$version/$zip",
    "hash": "$hash",
    "extract_dir": "termi-theme",
    "bin": "termi-theme.cmd",
    "checkver": "github",
    "autoupdate": {
        "url": "$repo_url/releases/download/v\$version/termi-theme_\$version_windows.zip",
        "extract_dir": "termi-theme"
    }
}
SCOOP

(cd dist && sha256sum "$deb" "$zip" termi-theme.json > SHA256SUMS)
rm -f dist/SHA256SUMS.asc
if [[ -n ${GPG_KEY:-} ]]; then
    args=(--batch --yes --armor --detach-sign)
    [[ $GPG_KEY == default ]] || args+=(--local-user "$GPG_KEY")
    if [[ -n ${GPG_PASSPHRASE:-} ]]; then
        args+=(--pinentry-mode loopback --passphrase-fd 0)
        gpg "${args[@]}" --output dist/SHA256SUMS.asc dist/SHA256SUMS <<< "$GPG_PASSPHRASE"
    else
        gpg "${args[@]}" --output dist/SHA256SUMS.asc dist/SHA256SUMS
    fi
    echo "Signed: dist/SHA256SUMS.asc"
fi

echo
echo "Release files for v$version:"
files=("$deb" "$zip" termi-theme.json SHA256SUMS)
if [[ -f dist/SHA256SUMS.asc ]]; then files+=(SHA256SUMS.asc); fi    # only signed releases have it
(cd dist && ls -l "${files[@]}")
