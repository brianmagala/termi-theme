#!/usr/bin/env bash
# Records docs/demo.svg (animated, for the README) and the screenshots in
# docs/ with tools/vtcapture.py. It runs termi-theme in a throwaway home with
# stand-in terminals and a neutral user and host name, so your own settings
# and names never appear. Needs python3 with Pillow for the PNG files.
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")/.."

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" docs
for tool in python3 sh bash cat dirname env grep readlink sleep stty tr; do
    ln -s "$(command -v "$tool")" "$tmp/bin/$tool"
done
printf '#!/bin/sh\necho "QTerminal 2.0.0"\n' > "$tmp/bin/qterminal"
printf '#!/bin/sh\necho "alacritty 0.15.1"\n' > "$tmp/bin/alacritty"
chmod +x "$tmp/bin/qterminal" "$tmp/bin/alacritty"

# Runs vtcapture as hacker@kali in a throwaway home of its own, so that the
# recordings can run side by side.
capture() {
    local home
    home=$(mktemp -d "$tmp/home.XXXXXX")
    unshare --user --map-root-user --uts sh -c 'hostname kali && exec "$@"' sh \
        env -i HOME="$home" PATH="$tmp/bin" USER=hacker LOGNAME=hacker \
        TERM=xterm-256color LANG=C.UTF-8 PYTHONDONTWRITEBYTECODE=1 \
        python3 tools/vtcapture.py "$@"
}

jobs=()
# The menu: pick prism, install it, back to the menu.
capture --size 30x100 --duration 24 --every 0.25 \
    --keys '2.6:j;3.1:j;3.6:j;4.1:j;4.6:j;5.1:j;6:\r;20.5:z;23.5:q' \
    --svg docs/demo.svg --title 'termi-theme' -- ./termi-theme &
jobs+=($!)

# Screenshots.
capture --size 30x100 --duration 6 --keys '3:jjjjjj;5.5:q' --snap 5 --png docs/menu.png -- ./termi-theme &
jobs+=($!)
capture --size 30x100 --duration 18 --keys '1:7;17:z;17.5:q' --snap 15.5 --png docs/install.png -- ./termi-theme &
jobs+=($!)
capture --size 30x100 --duration 6 --snap 3.6 --png docs/splash.png -- ./termi-theme splash &
jobs+=($!)
capture --size 24x80 --duration 5 --keys '0.8:d;1.9:w;2.3:d;4.5:q' --snap 3 --png docs/snake.png -- ./termi-theme snake &
jobs+=($!)
for job in "${jobs[@]}"; do wait "$job"; done

ls -l docs/demo.svg docs/*.png
