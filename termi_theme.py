#!/usr/bin/env python3
"""termi-theme engine: applies hacker-style color themes to Linux terminals.

Supports QTerminal (Kali's default) and GNOME Terminal permanently. Any other
terminal gets the colors for the current window only, via escape sequences.
"""
import argparse
import ast
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

VERSION = "1.1.0"

# palette: black red green yellow blue magenta cyan white, then bright versions
THEMES = {
    "matrix": {
        "about": "Classic green phosphor on black",
        "bg": "#000000", "fg": "#00ff41",
        "palette": "#0d0208 #ff3b3b #00c936 #b6e300 #00a86b #5fd38d #2ee6a6 #b8f5c4 "
                   "#3f6b4a #ff6b6b #00ff41 #dcff50 #19e68c #8dffb5 #7dffd0 #eaffee",
    },
    "ghost": {
        "about": "Icy cyan on midnight blue",
        "bg": "#050b14", "fg": "#9be8ff",
        "palette": "#0a1422 #ff5370 #2ee6a6 #ffd166 #3fa7ff #b18cff #00e5ff #cfeefc "
                   "#4d6a88 #ff7d93 #6dffc8 #ffe29a #7cc4ff #cdb3ff #7af2ff #ffffff",
    },
    "bloodmoon": {
        "about": "Red team crimson on black",
        "bg": "#0a0000", "fg": "#ff5c5c",
        "palette": "#1a0505 #ff2222 #c9a227 #ff9f1c #ff6b6b #e0529c #ff8c69 #f5cccc "
                   "#7d4545 #ff5555 #e8c547 #ffbf69 #ff9494 #ff85c0 #ffb199 #fff0f0",
    },
    "cyberpunk": {
        "about": "Neon pink and cyan on deep purple",
        "bg": "#0d0221", "fg": "#f2e9ff",
        "palette": "#1b0b3b #ff2a6d #05ffa1 #fcee0c #2d9bff #ff4fd8 #01f9ff #d9cdf5 "
                   "#6b5a99 #ff6b98 #6dffc6 #fff66b #7abfff #ff8ae6 #83fcff #ffffff",
    },
    "amber": {
        "about": "1980s amber CRT monitor",
        "bg": "#0f0800", "fg": "#ffb000",
        "palette": "#1c1000 #ff5a36 #d4a017 #ffcc33 #e08e00 #ff8c42 #f0c060 #ffe0a3 "
                   "#7f6030 #ff8566 #f2c230 #ffdd66 #ffae33 #ffab73 #ffd98a #fff4db",
    },
    "hackers-pub": {
        "about": "Neon hacker den: green with electric accents",
        "bg": "#0a0d0f", "fg": "#39ff14",
        "palette": "#151b20 #ff2e5f #39ff14 #ffe740 #00a8ff #ff2bd6 #00f0ff #c5d1db "
                   "#56636e #ff6b8f #8aff6e #fff38a #5cc8ff #ff7ae6 #73f7ff #ffffff",
    },
}


def env_dir(variable, default):
    return Path(os.environ.get(variable) or Path.home() / default)


CONFIG = env_dir("XDG_CONFIG_HOME", ".config")
BACKUP = env_dir("XDG_STATE_HOME", ".local/state") / "termi-theme" / "backup.json"
QT_INI = CONFIG / "qterminal.org" / "qterminal.ini"
QT_SCHEMES = CONFIG / "qterminal.org" / "color-schemes"
GNOME_KEYS = ("use-theme-colors", "background-color", "foreground-color", "palette")


def colors(theme):
    return theme["palette"].split()


def rgb(color):
    return tuple(int(color[i:i + 2], 16) for i in (1, 3, 5))


# --- backup -----------------------------------------------------------------

def load_backup():
    return json.loads(BACKUP.read_text()) if BACKUP.exists() else {}


def remember(key, value):
    """Save an original setting once, so 'reset' returns to the true original."""
    saved = load_backup()
    if key not in saved:
        saved[key] = value
        BACKUP.parent.mkdir(parents=True, exist_ok=True)
        BACKUP.write_text(json.dumps(saved, indent=2))


# --- QTerminal --------------------------------------------------------------

def qt_get_scheme():
    section = ""
    if QT_INI.exists():
        for line in QT_INI.read_text().splitlines():
            if line.startswith("["):
                section = line.strip()
            elif section == "[General]" and line.startswith("colorScheme="):
                return line.split("=", 1)[1]
    return None


def qt_set_scheme(name):
    """Change only the colorScheme line (None removes it)."""
    lines = QT_INI.read_text().splitlines() if QT_INI.exists() else []
    out, section, done = [], "", name is None
    for line in lines:
        if line.startswith("["):
            section = line.strip()
        elif section == "[General]" and line.startswith("colorScheme="):
            if name is not None:
                out.append(f"colorScheme={name}")
                done = True
            continue
        out.append(line)
    if not done:
        if "[General]" not in out:
            out[:0] = ["[General]", ""]
        out.insert(out.index("[General]") + 1, f"colorScheme={name}")
    QT_INI.parent.mkdir(parents=True, exist_ok=True)
    # Written in place: replacing the file would detach QTerminal's watcher.
    QT_INI.write_text("\n".join(out) + "\n")


def qt_scheme_text(name, theme):
    palette = colors(theme)
    entries = {
        "Background": theme["bg"], "BackgroundIntense": theme["bg"],
        "Foreground": theme["fg"], "ForegroundIntense": theme["fg"],
    }
    for i in range(8):
        entries[f"Color{i}"] = palette[i]
        entries[f"Color{i}Intense"] = palette[i + 8]
    text = f"[General]\nDescription=TermiTheme {name}\nOpacity=1\n"
    for key, color in entries.items():
        text += f"\n[{key}]\nColor={','.join(map(str, rgb(color)))}\n"
    return text


def qt_apply(name, theme):
    remember("qterminal", qt_get_scheme())
    QT_SCHEMES.mkdir(parents=True, exist_ok=True)
    scheme = QT_SCHEMES / f"TermiTheme-{name}.colorscheme"
    scheme.write_text(qt_scheme_text(name, theme))
    # A full path also works in a QTerminal that is already running, which only
    # scans for scheme names at startup. Paths the ini format would need to
    # escape fall back to the plain name.
    safe = re.fullmatch(r"[\w./ +-]+", str(scheme), re.ASCII)
    qt_set_scheme(str(scheme) if safe else scheme.stem)


# --- GNOME Terminal ---------------------------------------------------------

def gsettings(*args):
    result = subprocess.run(["gsettings", *args], capture_output=True, text=True)
    if result.returncode:
        raise RuntimeError(result.stderr.strip() or "gsettings failed")
    return result.stdout.strip()


def gnome_schema():
    profile = ast.literal_eval(
        gsettings("get", "org.gnome.Terminal.ProfilesList", "default"))
    return ("org.gnome.Terminal.Legacy.Profile:"
            f"/org/gnome/terminal/legacy/profiles:/:{profile}/")


def gnome_apply(name, theme):
    schema = gnome_schema()
    remember("gnome", {"schema": schema,
                       "values": {k: gsettings("get", schema, k) for k in GNOME_KEYS}})
    gsettings("set", schema, "background-color", theme["bg"])
    gsettings("set", schema, "foreground-color", theme["fg"])
    gsettings("set", schema, "palette", str(colors(theme)))
    gsettings("set", schema, "use-theme-colors", "false")


# --- commands ---------------------------------------------------------------

def cmd_list():
    current = Path(qt_get_scheme() or "").stem
    for name, theme in THEMES.items():
        swatch = "".join("\033[48;2;{};{};{}m  ".format(*rgb(c))
                         for c in [theme["bg"], theme["fg"], *colors(theme)[1:7]])
        mark = "*" if current == f"TermiTheme-{name}" else " "
        print(f"{mark} {name:<11} {swatch}\033[0m  {theme['about']}")


def cmd_apply(name):
    theme = THEMES[name]
    done, failed = [], False
    for label, binary, apply in (("QTerminal", "qterminal", qt_apply),
                                 ("GNOME Terminal", "gnome-terminal", gnome_apply)):
        if not shutil.which(binary):
            continue
        try:
            apply(name, theme)
            done.append(label)
        except (OSError, RuntimeError) as error:
            failed = True
            print(f"Could not theme {label}: {error}", file=sys.stderr)
    if done:
        print(f"Theme '{name}' applied to {' and '.join(done)}.")
        print("Open a new terminal window to see it.")
    elif not failed and sys.stdout.isatty():
        codes = "".join(f"\033]4;{i};{c}\007" for i, c in enumerate(colors(theme)))
        print(f"{codes}\033]10;{theme['fg']}\007\033]11;{theme['bg']}\007", end="")
        print(f"Theme '{name}' applied to this window only.")
    else:
        print("No supported terminal could be themed.", file=sys.stderr)
        return 1
    return int(failed)


def cmd_reset():
    saved = load_backup()
    if not saved:
        print("Nothing to reset: no theme has been applied.")
        return 0
    if "qterminal" in saved:
        qt_set_scheme(saved["qterminal"])
        for name in THEMES:
            (QT_SCHEMES / f"TermiTheme-{name}.colorscheme").unlink(missing_ok=True)
    if "gnome" in saved:
        for key, value in saved["gnome"]["values"].items():
            gsettings("set", saved["gnome"]["schema"], key, value)
    BACKUP.unlink()
    print("Original terminal colors restored.")
    return 0


def main():
    parser = argparse.ArgumentParser(prog="termi-theme")
    parser.add_argument("--version", action="version", version=f"termi-theme {VERSION}")
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("list", help="show all themes")
    sub.add_parser("names", help="print theme names only")
    sub.add_parser("apply", help="apply a theme").add_argument("theme", choices=THEMES)
    sub.add_parser("reset", help="restore your original colors")
    args = parser.parse_args()

    if args.command in ("apply", "reset") and os.environ.get("SUDO_USER"):
        print("Run termi-theme without sudo: colors are a per-user setting.",
              file=sys.stderr)
        return 1
    if args.command == "names":
        print("\n".join(THEMES))
        return 0
    if args.command == "list":
        cmd_list()
        return 0
    return cmd_apply(args.theme) if args.command == "apply" else cmd_reset()


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, RuntimeError, ValueError) as error:
        sys.exit(f"termi-theme: {error}")
