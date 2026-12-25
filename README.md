<div align="center">

# TERMI-THEME

**Hacker-grade color themes for your terminal, with a live menu, a boot splash and one-command undo.**

[![CI](https://github.com/brianmagala/termi-theme/actions/workflows/ci.yml/badge.svg)](https://github.com/brianmagala/termi-theme/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/brianmagala/termi-theme?color=00d75f)](https://github.com/brianmagala/termi-theme/releases/latest)
[![License: MIT](https://img.shields.io/badge/license-MIT-00afff)](LICENSE)
![Linux](https://img.shields.io/badge/Linux-Kali%20%7C%20Debian%20%7C%20Ubuntu-ff00d7)
![Windows](https://img.shields.io/badge/Windows-10%20%7C%2011-ffd700)

<img src="docs/demo.svg" alt="termi-theme live menu: moving $ border, gradient logo, demo snake, theme list with live preview, then installing the prism theme" width="100%">

</div>

## Why termi-theme

- **Thirteen themes:** matrix, ghost, bloodmoon, cyberpunk, amber,
  hackers-pub, prism, synthwave, ice, toxic, heist, blackout and aurora.
  Each one is tuned for bright text on a dark background.
- **Each theme is the whole show:** its own boot screen (matrix rain, the
  decrypting logo and the `$` loader), its own menu colors and its own snake.
- **Every terminal you have:** QTerminal (Kali's default), GNOME Terminal,
  Kitty, Alacritty, Konsole and Xfce Terminal on Linux; Windows Terminal, cmd
  and PowerShell on Windows. It applies a theme to all of them at once, and
  the window you are in changes right away.
- **A live menu:**
  - it recolors itself in each theme as you move through the list, with a
    preview of your terminal beside it;
  - a border of `$` signs with two comets running round it;
  - a logo that decrypts itself, and a Game of Life glider;
  - it fits the window, from 60×16 up: small ones get a compact menu, big ones
    a longer preview and a panel with your system and the theme's colors.
- **Snake you can play:** press `n` in the menu, or run `termi-theme snake`.
  It speeds up as you score, and your best score is kept.
- **The install sequence:** applying a theme plays its boot screen, then a
  package-style install, then **ACCESS GRANTED**. ([Is it real?](#is-the-install-sequence-real))
- **Safe:** no root and no network. `termi-theme reset` returns every file
  termi-theme touched to how it was.

| Live menu | Install sequence |
| --- | --- |
| ![Menu with the theme list and a live preview](docs/menu.png) | ![Installing the prism theme](docs/install.png) |
| **Boot screen** | **Snake** |
| ![Boot screen with matrix rain, the logo and the $ loader](docs/splash.png) | ![A game of snake](docs/snake.png) |

## Install

### Kali, Debian, Ubuntu and other apt systems

Add the termi-theme repository (once):

    sudo wget -O /etc/apt/keyrings/termi-theme.asc https://brianmagala.github.io/termi-theme/apt/termi-theme.asc
    echo "deb [signed-by=/etc/apt/keyrings/termi-theme.asc] https://brianmagala.github.io/termi-theme/apt ./" | sudo tee /etc/apt/sources.list.d/termi-theme.list
    sudo apt update

Then install it. New versions arrive with `apt upgrade`:

    sudo apt install termi-theme

Or install the package by itself, without the repository:

    wget https://github.com/brianmagala/termi-theme/releases/latest/download/termi-theme_2.1.0_all.deb
    sudo apt install ./termi-theme_2.1.0_all.deb

### Windows 10 and 11

With [Scoop](https://scoop.sh):

    scoop install https://github.com/brianmagala/termi-theme/releases/latest/download/termi-theme.json

Or download `termi-theme_2.1.0_windows.zip` from the
[latest release](https://github.com/brianmagala/termi-theme/releases/latest).
Unzip it, open cmd or PowerShell in the folder and run:

    .\termi-theme.cmd setup

Open a new window, and `termi-theme` works in both cmd and PowerShell. No
administrator rights are needed.

### From source

On any Linux with Python 3.8 or newer:

    git clone https://github.com/brianmagala/termi-theme
    cd termi-theme
    ./termi-theme

On Windows with [Git](https://git-scm.com/download/win), in cmd or PowerShell:

    git clone https://github.com/brianmagala/termi-theme
    cd termi-theme
    .\termi-theme.cmd setup

Then open a new window and run `termi-theme`. To try it without installing,
run `.\termi-theme.cmd` instead of the `setup` line.

## Use

    termi-theme                      # live menu
    termi-theme install prism        # apply a theme with the install sequence
    termi-theme apply matrix         # apply quietly (for scripts)
    termi-theme preview cyberpunk    # look before you apply
    termi-theme random
    termi-theme snake                # play snake in your theme's colors
    termi-theme reset                # back to your original colors

In the menu, use the arrow keys (or `j`/`k`) and Enter, or press a number
(`0` is the tenth theme; use the arrow keys for the rest).
On Linux you can also click a theme. Other keys:

| Key | Does |
| --- | --- |
| `x` | random theme |
| `n` | play snake |
| `r` | reset |
| `q` | quit |

In snake, steer with the arrow keys or WASD. `p` pauses, and `q` goes back.
Eat the `$$`; the walls and your own tail end the game.

### Make it yours

    termi-theme splash on            # short boot screen in every new terminal
    termi-theme prompt on            # two-line hacker prompt with git branch and exit status
    termi-theme auto amber matrix    # amber by day, matrix from 19:00
    termi-theme auto amber matrix --day-start 08:00 --night-start 20:00

Each of these has an `off`.

On Linux, these settings go in a marked block in `~/.bashrc` and `~/.zshrc`.
On Windows, they go in your PowerShell profile and the cmd prompt.

### Your own themes

    termi-theme create neon --from prism         # copy a theme to start from
    termi-theme import "Night Owl.json"          # or import a Windows Terminal scheme

Themes are small JSON files in `~/.config/termi-theme/themes/`. On Windows
they are in `%APPDATA%\termi-theme\themes`:

```json
{
  "name": "neon",
  "about": "My take on prism",
  "bg": "#07060f",
  "fg": "#f5f3ff",
  "cursor": "#ff3df2",
  "palette": ["#1a1830", "#ff3366", "#2bff88", "#ffd23f", "#3d8bff", "#c86bff", "#19e3ff", "#e8e6f5",
              "#5a5679", "#ff7a9c", "#7dffb8", "#ffe680", "#82b4ff", "#e0a6ff", "#8cf2ff", "#ffffff"]
}
```

### Take a theme anywhere

    termi-theme export hackers-pub kitty > hackers-pub.conf

The formats are kitty, alacritty, konsole, xfce4, windows-terminal, wezterm,
iterm2, vscode, xresources and termux.

### Tab completion

The .deb sets up bash, zsh and fish. From source, run
`termi-theme completion bash`, `zsh` or `fish`. On Windows, add this line to
your PowerShell profile:

    termi-theme completion powershell | Out-String | Invoke-Expression

## Is the install sequence real?

The install sequence is **a visual effect, and it is honest about it**:

- It downloads nothing and makes no network connections. The `termi://`
  addresses are not real servers.
- It never claims to run `apt` or `sudo`.
- The "packages" it lists are the real parts termi-theme writes: one for the
  palette, and one for each terminal it found.
- The real apply runs at the "Setting up" step. The result lines are the real
  result, errors included.

To skip it, use `termi-theme apply`, add `--no-fx`, or put `"fx": false` in
`~/.config/termi-theme/config.json`.

## Trust and safety

- **No root:** it refuses to change settings under sudo, because colors are
  a per-user setting.
- **No network:** nothing in termi-theme connects anywhere.
- **Undo:**
  - the first apply backs up every setting it changes;
  - `reset` restores those settings and deletes the files termi-theme created;
  - `doctor` shows everything termi-theme found and changed.
- **Readable:** the Linux version is about 3,000 lines of standard-library
  Python, and the Windows version one PowerShell script. Neither has
  dependencies.
- **Verifiable:** every release has a `SHA256SUMS` file. See
  [SECURITY.md](SECURITY.md) for how to check a download and how to report a
  problem.

## FAQ

**My terminal did not change.**
Run `termi-theme doctor` to see which terminals were found. Some terminals
only pick up the theme in new windows. In Windows Terminal, a profile that
sets its own color scheme keeps it. In Konsole, only the default profile
changes.

**The menu says the window is too small.**
The live menu needs 60×16 (61×16 on Windows), and drops the big logo below
80×24. Smaller windows get a plain numbered menu. Very wide windows also show
a panel with your system and the theme's colors.

**Does it work over SSH?**
Yes. The window recolor and the menu work in any terminal that understands
xterm color codes. Settings files are changed on the machine you are logged
into.

**How do I remove it?**
Run `termi-theme reset` first, then:
- Linux: `sudo apt remove termi-theme`. If you added the repository, also
  `sudo rm /etc/apt/sources.list.d/termi-theme.list /etc/apt/keyrings/termi-theme.asc`.
- Windows: `termi-theme uninstall`. It resets your colors, removes the
  files and takes the folder off your PATH.

## Contributing

New themes, terminals and fixes are welcome; see
[CONTRIBUTING.md](CONTRIBUTING.md). Changes are listed in
[CHANGELOG.md](CHANGELOG.md).

## License

MIT. See [LICENSE](LICENSE). The logo and art are original to this project.
