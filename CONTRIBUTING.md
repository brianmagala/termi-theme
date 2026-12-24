# Contributing

Thanks for helping! Themes, terminal support and bug fixes are all welcome.

## Add a theme

1. Start from an existing theme with `termi-theme create mytheme --from matrix`.
2. Edit `~/.config/termi-theme/themes/mytheme.json` and check it with
   `termi-theme preview mytheme` and `termi-theme apply mytheme`.
3. To ship it with termi-theme, add it to `themes.json`. Name it with 1 to 20
   lowercase letters, digits and dashes, describe it in 60 characters or
   fewer, and give it 16 palette colors. Keep the text readable: the
   foreground should stand out clearly from the background.
4. Run the tests (below).

## Project layout

| File | What it is |
| --- | --- |
| `termi_theme.py` | Linux engine and command line: themes, terminals, backup, shell setup |
| `termi_tui.py` | Live menu and effects: border, logo, snake, install sequence, splash |
| `termi-theme` | POSIX sh launcher |
| `termi_theme.ps1`, `termi-theme.cmd` | Windows version |
| `themes.json`, `art.json` | Built-in themes and logo art, shared by both |
| `tools/vtcapture.py` | Terminal emulator used for tests, screenshots and the demo |

The Python code uses only the standard library. The PowerShell script must
stay ASCII-only and must run on Windows PowerShell 5.1: build other
characters with `[char]`.

## Tests

    python3 -m unittest discover -s tests
    pwsh -File tests/smoke.ps1
    shellcheck termi-theme build-deb.sh build-release.sh setup-repo.sh

The tests never touch your real settings: they use temporary home folders.
To see the live menu without a person at the keyboard:

    tools/vtcapture.py --size 30x100 --keys '3:\e[B;5:q' --snap 4 --png shot.png -- ./termi-theme

## Pull requests

Keep each pull request to one change, describe what you tested, and add a
line to `CHANGELOG.md` under a new "Unreleased" heading.
