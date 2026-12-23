# TermiTheme

Hacker-style color themes for Linux terminals: `matrix`, `ghost`, `bloodmoon`,
`cyberpunk` and `amber`. Works with QTerminal (Kali's default) and GNOME Terminal.

## Install

    ./build-deb.sh
    sudo ./setup-repo.sh
    sudo apt install termi-theme -y

`setup-repo.sh` creates an apt repository in `/opt/termi-theme-repo` on this
machine only.

## Use

    termi-theme                 # menu
    termi-theme list
    termi-theme apply matrix
    termi-theme rain            # any key stops it
    termi-theme reset           # back to your original colors

Do not use sudo to run it: colors are a per-user setting.

## Uninstall

    termi-theme reset
    sudo apt remove termi-theme
    sudo ./setup-repo.sh --remove

## Files

- `termi-theme`: Bash front end (menu, matrix rain)
- `termi_theme.py`: Python engine (themes, apply, reset). Add themes to `THEMES`.
- `build-deb.sh`: builds the package
- `setup-repo.sh`: publishes it to the local apt repository

To release an update, raise `VERSION` in `termi_theme.py`, run both scripts again,
then `sudo apt install termi-theme`.
