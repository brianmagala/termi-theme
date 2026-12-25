# Changelog

All notable changes to termi-theme. Versions follow [Semantic Versioning](https://semver.org).

## 2.1.0 - 2026-12-25

### Added
- **Six themes**, which makes thirteen:
  - synthwave: 80s sunset orange and hot pink on dark purple;
  - ice: glacier blue and frost white on deep navy;
  - toxic: acid yellow-green on near-black;
  - heist: vault gold and money green on black;
  - blackout: black, white and grey, where only red has a color;
  - aurora: green, teal and violet on a night sky.
- `0` in the menu picks the tenth theme.
- **A signed apt repository**, so `sudo apt install termi-theme` works and
  updates arrive with `apt upgrade`. The README has the setup.

## 2.0.0 - 2026-12-24

### Added
- **prism**, a seventh theme: mixed neon spectrum (pink, green, gold, blue,
  violet, cyan) on deep space black.
- **New live menu:** a gradient TERMI-THEME logo that decrypts itself and
  glints, a Game of Life glider emblem and a demo snake.
  It also has the theme list with color swatches, a live preview of the
  selected theme, mouse support, and a status bar with the clock. The whole
  menu wears the colors of the theme you highlight.
- **A menu for every window size:**
  - from 60×16 up to 80×24, a compact menu with a one-line title;
  - tall windows preview a code sample, a log and a git diff;
  - wide windows add a panel with your system, the theme's contrast and all
    its colors;
  - in anything smaller, the plain menu gives the size the live one needs.
- **Boot screen:** matrix rain, the logo, the `$` loader and the boot log in
  one scene, drawn in the theme's own colors. It plays when you install a
  theme and with `termi-theme splash`; `splash on` plays a short one whenever
  a terminal opens.
- **Playable snake:** `n` in the menu, or `termi-theme snake`. Arrow keys or
  WASD, `p` to pause; it speeds up as you score and keeps your best score.
- **Install sequence:** `termi-theme install <theme>` plays the theme's boot
  screen, then a package-manager style install (index fetch, unpacking, progress bar, ACCESS GRANTED). It is
  a visual effect with no network access, and the real apply runs at its
  "Setting up" step. `--no-fx` or `"fx": false` turns it off.
- **More terminals:** Kitty, Alacritty, Konsole and Xfce Terminal, alongside
  QTerminal and GNOME Terminal. Terminals that support it change in the
  current window at once.
- **More commands:**
  - `preview`, `random` and `doctor`.
  - `export` to ten formats: kitty, alacritty, konsole, xfce4,
    windows-terminal, wezterm, iterm2, vscode, xresources and termux.
  - `create` and `import` for your own themes in
    `~/.config/termi-theme/themes`.
  - `prompt on|off`: a Kali-style two-line prompt for bash and zsh, or for
    PowerShell and cmd on Windows.
  - `auto <day> <night>`: switches themes with the time of day.
- **Packaging:**
  - Tab completion for bash, zsh, fish and PowerShell.
  - A man page and a release checksum file (`SHA256SUMS`).
  - CI on Linux and Windows.
- **Windows:** the same features in `termi_theme.ps1`. It runs with
  PowerShell 7 when that is installed, otherwise with Windows PowerShell 5.1.

### Changed
- Themes and logo art live in `themes.json` and `art.json`, shared by the
  Linux and Windows versions.
- `reset` continues past a terminal it cannot restore, and leaves no empty
  files or folders behind.

### Fixed
- **Windows `setup` could damage PATH:** when the user PATH had only one
  entry, as on a new Windows account, 1.1.0 joined its own folder onto that
  entry. `termi-theme` was then not found, and neither were the programs in
  the other folder. Running `setup` again, or `uninstall`, repairs it.
- **Windows `uninstall`** no longer ends with "The system cannot find the path
  specified" and an error code.

### Removed
- The separate matrix rain and `$` loader (`rain`, `loading` and their menu
  entries). Both are now part of every theme's boot screen.

## 1.1.0 - 2026-12-23

### Added
- The hackers-pub theme.
- A live menu inside a moving border of `$` signs, the `$` loader and matrix
  rain, in bright colors on black.

## 1.0.0 - 2026-12-23

### Added
- First release: matrix, ghost, bloodmoon, cyberpunk and amber themes for
  QTerminal and GNOME Terminal, with one-command reset.
- Windows version for Windows Terminal and the classic console.
