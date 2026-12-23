# TermiTheme

Hacker-style color themes for terminals: `matrix`, `ghost`, `bloodmoon`,
`cyberpunk`, `amber` and `hackers-pub`. On Linux it works with QTerminal (Kali's default) and
GNOME Terminal; on Windows with Windows Terminal and classic cmd and PowerShell
windows.

## Install

    ./build-deb.sh
    sudo ./setup-repo.sh
    sudo apt install termi-theme -y

`setup-repo.sh` creates an apt repository in `/opt/termi-theme-repo` on this
machine only.

## Use

    termi-theme                 # menu, inside a moving border of $ signs
    termi-theme list
    termi-theme apply matrix
    termi-theme rain            # any key stops it
    termi-theme loading         # $ signs running round a square, clockwise
    termi-theme reset           # back to your original colors

In a window of at least 80x24 the menu opens on its own screen, framed by $
signs with a bright trail running clockwise round the edge. Press a key to
choose (no Enter needed); the menu stays open, so you can try one theme after
another. q or Esc closes it and prints what was changed. Smaller windows get a
plain menu.

Do not use sudo to run it: colors are a per-user setting.

## Uninstall

    termi-theme reset
    sudo apt remove termi-theme
    sudo ./setup-repo.sh --remove

## Windows

Put `termi-theme.cmd` and `termi_theme.ps1` in one folder, open cmd or
PowerShell there and run:

    .\termi-theme.cmd install

Then open a new window. `termi-theme` now works in both cmd and PowerShell, with
the same commands as on Linux. No administrator rights are needed.

- Windows Terminal changes right away, in every open window. Profiles that set
  their own color scheme keep it. The first apply saves a copy of your settings
  as `settings.json.termi-theme-backup` next to the original.
- cmd and PowerShell windows outside Windows Terminal (the classic console) pick
  up the theme when you open a new one. Windows started from a shortcut that
  stores its own colors, such as the Start menu's Windows PowerShell, keep them.

To uninstall, run `termi-theme uninstall`: it resets your colors, removes the
files and takes the folder off your PATH.

## Files

- `termi-theme`: Bash front end (menu, matrix rain)
- `termi_theme.py`: Python engine (themes, apply, reset). Add themes to `THEMES`.
- `build-deb.sh`: builds the package
- `setup-repo.sh`: publishes it to the local apt repository
- `termi-theme.cmd`: Windows launcher, works from cmd and PowerShell
- `termi_theme.ps1`: Windows engine. Keep its themes in step with `termi_theme.py`.

To release an update, raise `VERSION` in `termi_theme.py` and `$Version` in
`termi_theme.ps1`, run both scripts again, then `sudo apt install termi-theme`.
