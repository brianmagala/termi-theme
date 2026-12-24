#!/usr/bin/env python3
"""termi-theme: hacker-grade color themes for Linux terminals (engine and CLI).

Themes QTerminal, GNOME Terminal, Kitty, Alacritty, Konsole and the Xfce
terminal permanently, and the current window right away. With no command it
opens the live menu (termi_tui.py). Every change is backed up once and undone
by 'termi-theme reset'. No root, no network.
"""
import argparse
import ast
import datetime
import json
import os
import random
import re
import shlex
import shutil
import signal
import subprocess
import sys
from pathlib import Path

VERSION = "2.0.0"
REPO = "https://github.com/brianmagala/termi-theme"
HERE = Path(__file__).resolve().parent
DATA_DIRS = (HERE, Path("/usr/share/termi-theme"))


def env_dir(variable, default):
    return Path(os.environ.get(variable) or Path.home() / default)


CONFIG = env_dir("XDG_CONFIG_HOME", ".config")
DATA = env_dir("XDG_DATA_HOME", ".local/share")
STATE = env_dir("XDG_STATE_HOME", ".local/state") / "termi-theme"
BACKUP = STATE / "backup.json"
USER_DIR = CONFIG / "termi-theme"
USER_THEMES = USER_DIR / "themes"
SETTINGS = USER_DIR / "config.json"

NAME = re.compile(r"[a-z0-9][a-z0-9-]{0,19}\Z")
HEX = re.compile(r"#[0-9a-fA-F]{6}\Z")
ANSI_NAMES = ("black", "red", "green", "yellow", "blue", "magenta", "cyan", "white")
FAILURES = (OSError, RuntimeError, ValueError, subprocess.SubprocessError)


def warn(text):
    print(f"termi-theme: {text}", file=sys.stderr)


def data_file(name):
    for folder in DATA_DIRS:
        if (folder / name).is_file():
            return folder / name
    raise OSError(f"{name} is missing; reinstall termi-theme")


def rgb(color):
    return tuple(int(color[i:i + 2], 16) for i in (1, 3, 5))


def join_names(names):
    return names[0] if len(names) == 1 else ", ".join(names[:-1]) + " and " + names[-1]


# --- themes -----------------------------------------------------------------

def check_theme(name, data):
    """Returns a clean copy of a theme, or raises ValueError saying what is wrong."""
    if not isinstance(name, str) or not NAME.match(name):
        raise ValueError(f"bad theme name {name!r}: use 1-20 lowercase letters, digits and dashes")
    if not isinstance(data, dict):
        raise ValueError(f"{name}: a theme must be a JSON object")
    palette = data.get("palette")
    if isinstance(palette, str):
        palette = palette.split()
    if not isinstance(palette, list) or len(palette) != 16:
        raise ValueError(f"{name}: 'palette' needs 16 colors")
    theme = {
        "about": " ".join(str(data.get("about") or "Custom theme").split())[:60],
        "bg": data.get("bg"), "fg": data.get("fg"),
        "cursor": data.get("cursor") or data.get("fg"),
        "palette": palette,
    }
    for color in (theme["bg"], theme["fg"], theme["cursor"], *palette):
        if not isinstance(color, str) or not HEX.match(color):
            raise ValueError(f"{name}: {color!r} is not a #rrggbb color")
    theme.update({key: theme[key].lower() for key in ("bg", "fg", "cursor")})
    theme["palette"] = [color.lower() for color in palette]
    return theme


def load_themes(user=True):
    builtin = json.loads(data_file("themes.json").read_text(encoding="utf-8"))
    themes = {name: check_theme(name, data) for name, data in builtin.items()}
    if user and USER_THEMES.is_dir():
        for path in sorted(USER_THEMES.glob("*.json")):
            try:
                data = json.loads(path.read_text(encoding="utf-8"))
                name = data.get("name") or path.stem
                if name in builtin:
                    raise ValueError(f"'{name}' is a built-in theme name")
                themes[name] = dict(check_theme(name, data), user=True)
            except (OSError, ValueError, AttributeError) as error:
                warn(f"skipping {path}: {error}")
    return themes


def slug(text):
    return re.sub(r"[^a-z0-9]+", "-", str(text).lower()).strip("-")[:20].strip("-")


def convert_scheme(data, fallback_name):
    """Turns a theme file, or a Windows Terminal color scheme, into (name, theme)."""
    if not isinstance(data, dict):
        raise ValueError("expected a JSON object")
    if "palette" not in data and "background" in data and "black" in data:
        wt = ("black", "red", "green", "yellow", "blue", "purple", "cyan", "white")
        palette = [data.get(key) for key in wt]
        palette += [data.get("bright" + key.capitalize()) for key in wt]
        data = {"about": f"Imported from {data.get('name', fallback_name)}",
                "bg": data["background"], "fg": data.get("foreground"),
                "cursor": data.get("cursorColor"), "palette": palette, "name": data.get("name")}
    name = slug(data.get("name") or fallback_name)
    return name, check_theme(name, data)


def save_user_theme(name, theme):
    USER_THEMES.mkdir(parents=True, exist_ok=True)
    path = USER_THEMES / f"{name}.json"
    body = {"name": name, "about": theme["about"], "bg": theme["bg"], "fg": theme["fg"],
            "cursor": theme["cursor"], "palette": theme["palette"]}
    path.write_text(json.dumps(body, indent=2) + "\n", encoding="utf-8")
    return path


# --- backup and settings ----------------------------------------------------

def load_backup():
    return json.loads(BACKUP.read_text()) if BACKUP.exists() else {}


def save_backup(saved):
    BACKUP.parent.mkdir(parents=True, exist_ok=True)
    BACKUP.write_text(json.dumps(saved, indent=2))


def forget_backup():
    BACKUP.unlink(missing_ok=True)
    try:
        STATE.rmdir()
    except OSError:
        pass


def remember(key, value):
    """Saves an original setting once, so 'reset' returns to the true original."""
    saved = load_backup()
    if key not in saved:
        saved[key] = value
        save_backup(saved)


DEFAULT_SETTINGS = {"splash": False, "prompt": False, "auto": None, "fx": True}


def load_settings():
    settings = dict(DEFAULT_SETTINGS)
    if SETTINGS.exists():
        settings.update(json.loads(SETTINGS.read_text()))
    return settings


def save_settings(settings):
    USER_DIR.mkdir(parents=True, exist_ok=True)
    SETTINGS.write_text(json.dumps(settings, indent=2) + "\n")


def snake_best():
    """The best snake score so far."""
    try:
        return max(0, int(load_settings().get("snake_best", 0)))
    except (OSError, ValueError, TypeError):
        return 0


def save_snake_best(score):
    if os.environ.get("SUDO_USER"):
        return                  # would leave a settings file owned by root
    try:
        save_settings(dict(load_settings(), snake_best=score))
    except (OSError, ValueError):
        pass                    # a score is not worth stopping the game for


# --- small file helpers -----------------------------------------------------

def read_lines(path):
    return path.read_text().splitlines() if path.exists() else []


def write_lines(path, lines):
    path.parent.mkdir(parents=True, exist_ok=True)
    # Written in place: replacing the file would detach watchers such as QTerminal's.
    path.write_text("\n".join(lines) + "\n")


def ini_key(line):
    return line.split("=", 1)[0].strip() if "=" in line else None


def ini_get(path, section, key):
    current = ""
    for line in read_lines(path):
        stripped = line.strip()
        if stripped.startswith("["):
            current = stripped
        elif current == f"[{section}]" and ini_key(stripped) == key:
            return stripped.split("=", 1)[1].strip()
    return None


def ini_set(path, section, key, value):
    """Sets key in [section] where it already is, or removes it when value is
    None; every other line stays as it was, in the same order."""
    if value is None and not path.exists():
        return
    lines, header = read_lines(path), f"[{section}]"
    start, end = None, None
    for i, line in enumerate(lines):
        if line.strip().startswith("["):
            if start is not None:
                end = i
                break
            if line.strip() == header:
                start = i
    if start is None:
        if value is None:
            return
        if lines and lines[-1].strip():
            lines.append("")
        lines += [header, f"{key}={value}"]
    else:
        end = len(lines) if end is None else end
        found = [i for i in range(start + 1, end) if ini_key(lines[i].strip()) == key]
        for i in reversed(found[1:] if value is not None else found):
            del lines[i]
        if value is not None and found:
            lines[found[0]] = f"{key}={value}"
        elif value is not None:
            at = end
            while at > start + 1 and not lines[at - 1].strip():
                at -= 1
            lines.insert(at, f"{key}={value}")
    if value is None and not any("=" in line for line in lines):
        path.unlink()       # nothing but empty sections left: a file termi-theme made
        return
    write_lines(path, lines)


def tool_version(binary):
    """Returns the version of a program as a tuple of numbers, or None."""
    try:
        result = subprocess.run([binary, "--version"], capture_output=True, text=True, timeout=5)
    except (OSError, subprocess.SubprocessError):
        return None
    match = re.search(r"(\d+)\.(\d+)(?:\.(\d+))?", result.stdout + result.stderr)
    return tuple(int(part or 0) for part in match.groups()) if match else None


def signal_own(process_name, signum):
    """Sends a signal to this user's processes with the given name."""
    for entry in Path("/proc").glob("[0-9]*"):
        try:
            if (entry / "comm").read_text().strip() == process_name and entry.stat().st_uid == os.getuid():
                os.kill(int(entry.name), signum)
        except (OSError, ValueError):
            pass


def scheme_text(name, theme):
    """A Konsole / QTerminal .colorscheme file."""
    palette = theme["palette"]
    entries = {"Background": theme["bg"], "BackgroundIntense": theme["bg"],
               "Foreground": theme["fg"], "ForegroundIntense": theme["fg"]}
    for i in range(8):
        entries[f"Color{i}"] = palette[i]
        entries[f"Color{i}Intense"] = palette[i + 8]
    text = f"[General]\nDescription=TermiTheme {name}\nOpacity=1\n"
    for key, color in entries.items():
        text += f"\n[{key}]\nColor={','.join(map(str, rgb(color)))}\n"
    return text


def write_scheme(folder, name, theme):
    folder.mkdir(parents=True, exist_ok=True)
    path = folder / f"TermiTheme-{name}.colorscheme"
    path.write_text(scheme_text(name, theme))
    return path


def remove_schemes(folder):
    for path in folder.glob("TermiTheme-*.colorscheme"):
        path.unlink(missing_ok=True)
    try:
        folder.rmdir()      # only if that left it empty
    except OSError:
        pass


# --- QTerminal --------------------------------------------------------------

QT_INI = CONFIG / "qterminal.org" / "qterminal.ini"
QT_SCHEMES = CONFIG / "qterminal.org" / "color-schemes"


def qt_apply(name, theme):
    remember("qterminal", ini_get(QT_INI, "General", "colorScheme"))
    scheme = write_scheme(QT_SCHEMES, name, theme)
    # A full path also works in a QTerminal that is already running, which only
    # scans for scheme names at startup. Paths the ini format would need to
    # escape fall back to the plain name.
    safe = re.fullmatch(r"[\w./ +-]+", str(scheme), re.ASCII)
    ini_set(QT_INI, "General", "colorScheme", str(scheme) if safe else scheme.stem)


def qt_reset(original):
    ini_set(QT_INI, "General", "colorScheme", original)
    remove_schemes(QT_SCHEMES)


# --- GNOME Terminal ---------------------------------------------------------

GNOME_KEYS = ("use-theme-colors", "background-color", "foreground-color", "palette")


def gsettings(*args):
    result = subprocess.run(["gsettings", *args], capture_output=True, text=True, timeout=15)
    if result.returncode:
        raise RuntimeError(result.stderr.strip() or "gsettings failed")
    return result.stdout.strip()


def gnome_schema():
    profile = ast.literal_eval(gsettings("get", "org.gnome.Terminal.ProfilesList", "default"))
    return f"org.gnome.Terminal.Legacy.Profile:/org/gnome/terminal/legacy/profiles:/:{profile}/"


def gnome_apply(name, theme):
    schema = gnome_schema()
    remember("gnome", {"schema": schema, "values": {k: gsettings("get", schema, k) for k in GNOME_KEYS}})
    gsettings("set", schema, "background-color", theme["bg"])
    gsettings("set", schema, "foreground-color", theme["fg"])
    gsettings("set", schema, "palette", str(theme["palette"]))
    gsettings("set", schema, "use-theme-colors", "false")


def gnome_reset(saved):
    for key, value in saved["values"].items():
        gsettings("set", saved["schema"], key, value)


# --- Kitty ------------------------------------------------------------------

KITTY_DIR = CONFIG / "kitty"
KITTY_LINES = ["# added by termi-theme", "include termi-theme.conf"]


def kitty_text(name, theme):
    lines = [f"# TermiTheme {name}: {theme['about']}", f"foreground {theme['fg']}",
             f"background {theme['bg']}", f"cursor {theme['cursor']}",
             f"selection_background {theme['palette'][8]}", f"selection_foreground {theme['fg']}"]
    lines += [f"color{i} {color}" for i, color in enumerate(theme["palette"])]
    return "\n".join(lines) + "\n"


def kitty_apply(name, theme):
    conf = KITTY_DIR / "kitty.conf"
    remember("kitty", {"created": not conf.exists()})
    KITTY_DIR.mkdir(parents=True, exist_ok=True)
    (KITTY_DIR / "termi-theme.conf").write_text(kitty_text(name, theme))
    lines = read_lines(conf)
    if KITTY_LINES[1] not in lines:
        # Last, so these colors win over any set earlier in kitty.conf.
        write_lines(conf, lines + KITTY_LINES)
    signal_own("kitty", signal.SIGUSR1)   # kitty reloads its config


def kitty_reset(saved):
    conf = KITTY_DIR / "kitty.conf"
    if conf.exists():
        lines = [line for line in read_lines(conf) if line not in KITTY_LINES]
        if saved.get("created") and not any(line.strip() for line in lines):
            conf.unlink()
        else:
            write_lines(conf, lines)
    (KITTY_DIR / "termi-theme.conf").unlink(missing_ok=True)
    signal_own("kitty", signal.SIGUSR1)


# --- Alacritty --------------------------------------------------------------

ALA_DIR = CONFIG / "alacritty"
ALA_MARK = "# termi-theme"


def alacritty_text(name, theme):
    p = theme["palette"]
    out = [f"# TermiTheme {name}: {theme['about']}", "[colors.primary]",
           f'background = "{theme["bg"]}"', f'foreground = "{theme["fg"]}"', "",
           "[colors.cursor]", f'cursor = "{theme["cursor"]}"', f'text = "{theme["bg"]}"']
    for table, offset in (("normal", 0), ("bright", 8)):
        out += ["", f"[colors.{table}]"] + [f'{n} = "{p[i + offset]}"' for i, n in enumerate(ANSI_NAMES)]
    return "\n".join(out) + "\n"


def alacritty_apply(name, theme):
    conf, theme_file = ALA_DIR / "alacritty.toml", ALA_DIR / "termi-theme.toml"
    if not conf.exists() and (ALA_DIR / "alacritty.yml").exists():
        raise RuntimeError("it still uses alacritty.yml; convert it with 'alacritty migrate' first")
    remember("alacritty", {"created": not conf.exists()})
    ALA_DIR.mkdir(parents=True, exist_ok=True)
    theme_file.write_text(alacritty_text(name, theme))
    text = conf.read_text() if conf.exists() else ""
    quoted = json.dumps(str(theme_file))
    if quoted in text:
        return
    if re.search(r"^\s*import\s*=\s*\[", text, re.M):
        def add(match):
            inner = match.group(2).rstrip()
            sep = "" if not inner.strip() else (" " if inner.endswith(",") else ", ")
            return match.group(1) + inner + sep + quoted + match.group(3)
        text = re.sub(r"(^\s*import\s*=\s*\[)(.*?)(\])", add, text, count=1, flags=re.M | re.S)
    elif (tool_version("alacritty") or (0, 14)) < (0, 14):
        text = f"import = [{quoted}]  {ALA_MARK}\n" + text
    elif re.search(r"^\[general\]\s*(#.*)?$", text, re.M):
        text = re.sub(r"^\[general\].*$", lambda m: f"{m.group(0)}\nimport = [{quoted}]  {ALA_MARK}",
                      text, count=1, flags=re.M)
    else:
        text = text.rstrip("\n") + ("\n\n" if text.strip() else "")
        text += f"[general]  {ALA_MARK}\nimport = [{quoted}]  {ALA_MARK}\n"
    conf.write_text(text)


def alacritty_reset(saved):
    conf, theme_file = ALA_DIR / "alacritty.toml", ALA_DIR / "termi-theme.toml"
    if conf.exists():
        quoted = re.escape(json.dumps(str(theme_file)))
        lines = [line for line in conf.read_text().splitlines() if not line.rstrip().endswith(ALA_MARK)]
        text = "\n".join(lines) + "\n"
        text = re.sub(r",\s*" + quoted, "", text)
        text = re.sub(quoted + r"\s*,?\s*", "", text)
        if saved.get("created") and not text.strip():
            conf.unlink()
        else:
            conf.write_text(text)
    theme_file.unlink(missing_ok=True)


# --- Konsole ----------------------------------------------------------------

KONSOLE_DIR = DATA / "konsole"
KONSOLERC = CONFIG / "konsolerc"


def konsole_apply(name, theme):
    write_scheme(KONSOLE_DIR, name, theme)
    default = ini_get(KONSOLERC, "Desktop Entry", "DefaultProfile")
    if default and default != "TermiTheme.profile" and (KONSOLE_DIR / default).exists():
        profile = KONSOLE_DIR / default
        remember("konsole", {"profile": default, "scheme": ini_get(profile, "Appearance", "ColorScheme")})
    else:
        # Konsole's built-in profile cannot be edited: add one and make it the default.
        remember("konsole", {"profile": None, "default": default})
        profile = KONSOLE_DIR / "TermiTheme.profile"
        if not profile.exists():
            write_lines(profile, ["[General]", "Name=TermiTheme", "Parent=FALLBACK/"])
        ini_set(KONSOLERC, "Desktop Entry", "DefaultProfile", "TermiTheme.profile")
    ini_set(profile, "Appearance", "ColorScheme", f"TermiTheme-{name}")


def konsole_reset(saved):
    if saved.get("profile"):
        ini_set(KONSOLE_DIR / saved["profile"], "Appearance", "ColorScheme", saved.get("scheme"))
    else:
        ini_set(KONSOLERC, "Desktop Entry", "DefaultProfile", saved.get("default"))
        (KONSOLE_DIR / "TermiTheme.profile").unlink(missing_ok=True)
    remove_schemes(KONSOLE_DIR)


# --- Xfce terminal ----------------------------------------------------------

XFCE_RC = CONFIG / "xfce4" / "terminal" / "terminalrc"
XFCONF = (("/color-foreground", "string", "ColorForeground"),
          ("/color-background", "string", "ColorBackground"),
          ("/color-palette", "string", "ColorPalette"),
          ("/color-cursor", "string", "ColorCursor"),
          ("/color-cursor-use-default", "bool", "ColorCursorUseDefault"),
          ("/color-use-theme", "bool", None))


def xfconf(*args):
    return subprocess.run(["xfconf-query", "-c", "xfce4-terminal", *args],
                          capture_output=True, text=True, timeout=10)


def xfce_values(theme):
    return {"/color-foreground": theme["fg"], "/color-background": theme["bg"],
            "/color-palette": ";".join(theme["palette"]), "/color-cursor": theme["cursor"],
            "/color-cursor-use-default": "false", "/color-use-theme": "false"}


def xfce_apply(name, theme):
    values = xfce_values(theme)
    # Xfce Terminal 1.1 and later keep their settings in xfconf, older ones in terminalrc.
    if (tool_version("xfce4-terminal") or (0,)) >= (1, 1) and shutil.which("xfconf-query"):
        originals = {}
        for prop, kind, _ in XFCONF:
            result = xfconf("-p", prop)
            originals[prop] = [kind, result.stdout.strip()] if result.returncode == 0 else None
        remember("xfce", {"mode": "xfconf", "values": originals})
        for prop, kind, _ in XFCONF:
            result = xfconf("-p", prop, "-n", "-t", kind, "-s", values[prop])
            if result.returncode:
                raise RuntimeError(result.stderr.strip() or "xfconf-query failed")
    else:
        keys = [(prop, key) for prop, _, key in XFCONF if key]
        remember("xfce", {"mode": "rc", "values": {key: ini_get(XFCE_RC, "Configuration", key) for _, key in keys}})
        for prop, key in keys:
            value = values[prop].upper() if values[prop] == "false" else values[prop]
            ini_set(XFCE_RC, "Configuration", key, value)


def xfce_reset(saved):
    for prop, value in saved["values"].items():
        if saved["mode"] == "rc":
            ini_set(XFCE_RC, "Configuration", prop, value)
        elif value is None:
            xfconf("-p", prop, "-r")
        else:
            xfconf("-p", prop, "-n", "-t", value[0], "-s", value[1])


# --- applying ---------------------------------------------------------------

TARGETS = (
    ("qterminal", "QTerminal", "qterminal", qt_apply, qt_reset),
    ("gnome", "GNOME Terminal", "gnome-terminal", gnome_apply, gnome_reset),
    ("kitty", "Kitty", "kitty", kitty_apply, kitty_reset),
    ("alacritty", "Alacritty", "alacritty", alacritty_apply, alacritty_reset),
    ("konsole", "Konsole", "konsole", konsole_apply, konsole_reset),
    ("xfce", "Xfce Terminal", "xfce4-terminal", xfce_apply, xfce_reset),
)


def detected_terminals():
    return [label for _, label, binary, _, _ in TARGETS if shutil.which(binary)]


def current_theme():
    saved = load_backup()
    if saved.get("current"):
        return saved["current"]
    # Version 1 did not record it; its QTerminal scheme name tells.
    stem = Path(ini_get(QT_INI, "General", "colorScheme") or "").stem
    return stem[len("TermiTheme-"):] if saved and stem.startswith("TermiTheme-") else None


def set_current(name):
    saved = load_backup()
    saved["current"] = name
    save_backup(saved)


def osc_apply(theme):
    """Recolors the current window at once, where the terminal supports it."""
    if not sys.stdout.isatty():
        return False
    codes = "".join(f"\033]4;{i};{c}\007" for i, c in enumerate(theme["palette"]))
    sys.stdout.write(f"{codes}\033]10;{theme['fg']}\007\033]11;{theme['bg']}\007\033]12;{theme['cursor']}\007")
    sys.stdout.flush()
    return True


def osc_reset():
    if sys.stdout.isatty():
        sys.stdout.write("\033]104\007\033]110\007\033]111\007\033]112\007")
        sys.stdout.flush()


def apply_theme(name, themes=None, window=True):
    """Applies a theme everywhere it can. Returns (message lines, exit code)."""
    theme = (themes or load_themes())[name]
    done, lines = [], []
    for _, label, binary, apply, _ in TARGETS:
        if shutil.which(binary):
            try:
                apply(name, theme)
                done.append(label)
            except FAILURES as error:
                lines.append(f"Could not theme {label}: {error}")
    # window: True recolors this window now, "caller" leaves that to the caller.
    recolored = (window == "caller" and sys.stdout.isatty()) or (window is True and osc_apply(theme))
    if done:
        set_current(name)
        failed = len(lines)
        lines.append(f"Theme '{name}' applied to {join_names(done)}.")
        lines.append("New windows open in it" + (", and this one changed already." if recolored else "."))
        return lines, int(bool(failed))
    if recolored and not lines:
        return [f"Theme '{name}' applied to this window only (no supported terminal found)."], 0
    return lines + ["No supported terminal could be themed."], 1


def reset_all(window=True):
    saved = load_backup()
    originals = {key: value for key, value in saved.items() if key != "current"}
    if window:
        osc_reset()
    if not originals:
        forget_backup()
        return ["Nothing to reset: no theme has been applied."], 0
    handlers = {key: (label, reset) for key, label, _, _, reset in TARGETS}
    failed, lines = {}, []
    for key, value in originals.items():
        if key not in handlers:
            continue
        label, reset = handlers[key]
        try:
            reset(value)
        except FAILURES as error:
            failed[key] = value
            lines.append(f"Could not reset {label}: {error}")
    if failed:
        save_backup(failed)
        lines.append("Some colors could not be restored; run 'termi-theme reset' again.")
    else:
        forget_backup()
        lines.append("Original terminal colors restored.")
    return lines, int(bool(failed))


def pick_random(themes):
    choices = [name for name in themes if name != current_theme()] or list(themes)
    return random.choice(choices)


def parse_clock(text):
    match = re.fullmatch(r"([01]?\d|2[0-3]):([0-5]\d)", text or "")
    if not match:
        raise ValueError(f"'{text}' is not a time like 07:00")
    return datetime.time(int(match.group(1)), int(match.group(2)))


def auto_choice(auto, now=None):
    """The theme the day/night schedule wants at this moment."""
    now = (now or datetime.datetime.now()).time()
    day, night = parse_clock(auto["day_start"]), parse_clock(auto["night_start"])
    is_day = day <= now < night if day < night else not (night <= now < day)
    return auto["day"] if is_day else auto["night"]


# --- export -----------------------------------------------------------------

FORMATS = ("kitty", "alacritty", "konsole", "xfce4", "windows-terminal", "wezterm",
           "iterm2", "vscode", "xresources", "termux")


def export_theme(name, theme, fmt):
    p, bg, fg, cursor = theme["palette"], theme["bg"], theme["fg"], theme["cursor"]
    title = f"TermiTheme {name}"
    if fmt == "kitty":
        return kitty_text(name, theme)
    if fmt == "alacritty":
        return alacritty_text(name, theme)
    if fmt == "konsole":
        return scheme_text(name, theme)
    if fmt == "xfce4":
        return (f"[Scheme]\nName={title}\nColorForeground={fg}\nColorBackground={bg}\n"
                f"ColorCursor={cursor}\nColorPalette={';'.join(p)}\n")
    if fmt == "windows-terminal":
        wt = ("black", "red", "green", "yellow", "blue", "purple", "cyan", "white")
        scheme = {"name": title, "background": bg, "foreground": fg, "cursorColor": cursor,
                  "selectionBackground": p[8]}
        for i, key in enumerate(wt):
            scheme[key] = p[i]
            scheme["bright" + key.capitalize()] = p[i + 8]
        return json.dumps(scheme, indent=4) + "\n"
    if fmt == "wezterm":
        def array(colors):
            return "[" + ", ".join(f'"{c}"' for c in colors) + "]"
        return (f'[colors]\nforeground = "{fg}"\nbackground = "{bg}"\ncursor_bg = "{cursor}"\n'
                f'cursor_border = "{cursor}"\ncursor_fg = "{bg}"\nselection_bg = "{p[8]}"\n'
                f'selection_fg = "{fg}"\nansi = {array(p[:8])}\nbrights = {array(p[8:])}\n\n'
                f'[metadata]\nname = "{title}"\n')
    if fmt == "iterm2":
        def entry(key, color):
            r, g, b = (value / 255 for value in rgb(color))
            return (f"\t<key>{key}</key>\n\t<dict>\n\t\t<key>Blue Component</key>\n\t\t<real>{b:.6f}</real>\n"
                    f"\t\t<key>Color Space</key>\n\t\t<string>sRGB</string>\n"
                    f"\t\t<key>Green Component</key>\n\t\t<real>{g:.6f}</real>\n"
                    f"\t\t<key>Red Component</key>\n\t\t<real>{r:.6f}</real>\n\t</dict>\n")
        body = "".join(entry(f"Ansi {i} Color", c) for i, c in enumerate(p))
        body += entry("Background Color", bg) + entry("Foreground Color", fg)
        body += entry("Cursor Color", cursor) + entry("Selection Color", p[8])
        return ('<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" '
                '"http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n<plist version="1.0">\n<dict>\n'
                + body + "</dict>\n</plist>\n")
    if fmt == "vscode":
        colors = {"terminal.background": bg, "terminal.foreground": fg, "terminalCursor.foreground": cursor}
        for i, key in enumerate(ANSI_NAMES):
            colors["terminal.ansi" + key.capitalize()] = p[i]
            colors["terminal.ansiBright" + key.capitalize()] = p[i + 8]
        return json.dumps({"workbench.colorCustomizations": colors}, indent=4) + "\n"
    if fmt == "xresources":
        lines = [f"! {title}", f"*.foreground: {fg}", f"*.background: {bg}", f"*.cursorColor: {cursor}"]
        return "\n".join(lines + [f"*.color{i}: {c}" for i, c in enumerate(p)]) + "\n"
    if fmt == "termux":
        lines = [f"# {title}", f"foreground={fg}", f"background={bg}", f"cursor={cursor}"]
        return "\n".join(lines + [f"color{i}={c}" for i, c in enumerate(p)]) + "\n"
    raise ValueError(f"unknown format '{fmt}'; choose from: {', '.join(FORMATS)}")


# --- shell integration: prompt, splash and day/night ------------------------

RC_START, RC_END = "# >>> termi-theme >>>", "# <<< termi-theme <<<"

PROMPT_BASH = r"""# termi-theme hacker prompt for bash. Turn it off with: termi-theme prompt off
# Colors come from the terminal palette, so the prompt follows the active theme.
__termi_theme_prompt() {
    __termi_status=$?
    __termi_branch=$(git symbolic-ref --short HEAD 2>/dev/null) || __termi_branch=''
    local user='\[\e[1;34m\]' line='\[\e[0;32m\]' mark='$'
    if ((EUID == 0)); then user='\[\e[1;31m\]' mark='#'; fi
    # Values are referenced, never pasted in, so odd branch names cannot run code.
    PS1="${line}┌──(${user}\u㉿\h${line})-[\[\e[0;1m\]\w${line}]"
    if [[ -n $__termi_branch ]]; then PS1+="-[\[\e[0;35m\]⎇ \${__termi_branch}${line}]"; fi
    if ((__termi_status)); then PS1+="-[\[\e[0;31m\]✗ \${__termi_status}${line}]"; fi
    PS1+="\n${line}└─${user}${mark}\[\e[0m\] "
}
case ";${PROMPT_COMMAND-};" in
    *__termi_theme_prompt*) ;;
    *) PROMPT_COMMAND="__termi_theme_prompt${PROMPT_COMMAND:+; $PROMPT_COMMAND}" ;;
esac
"""

PROMPT_ZSH = r"""# termi-theme hacker prompt for zsh. Turn it off with: termi-theme prompt off
# Colors come from the terminal palette, so the prompt follows the active theme.
autoload -Uz add-zsh-hook
setopt PROMPT_SUBST
__termi_theme_precmd() {
    local branch
    branch=$(git symbolic-ref --short HEAD 2>/dev/null) || branch=''
    # The branch name is escaped for prompt expansion and only ever referenced,
    # so odd names cannot run code or change colors.
    __termi_git=''
    [[ -n $branch ]] && __termi_git="-[%F{magenta}⎇ ${branch//\%/%%}%F{green}]"
}
add-zsh-hook precmd __termi_theme_precmd
PROMPT='%F{green}┌──(%B%(#.%F{red}.%F{blue})%n㉿%m%b%F{green})-[%B%F{white}%~%b%F{green}]${__termi_git}%(?..-[%F{red}✗ %?%F{green}])
%F{green}└─%B%(#.%F{red}#.%F{blue}$)%b%f '
"""


def launcher():
    """The command that starts this copy of termi-theme."""
    if HERE == Path("/usr/lib/termi-theme"):
        return "/usr/bin/termi-theme"
    return str(HERE / "termi-theme")


def rc_files():
    shell = os.environ.get("SHELL", "")
    found = []
    for name, kind in ((".bashrc", "bash"), (".zshrc", "zsh")):
        path = Path.home() / name
        if path.exists() or shell.endswith(kind):
            found.append((path, kind))
    return found


def rc_block(kind, settings):
    run = shlex.quote(launcher())
    lines = [RC_START, "# Managed by termi-theme: 'splash off', 'prompt off' and 'auto off' remove it."]
    if settings.get("splash") or settings.get("auto"):
        lines.append(f'case $- in *i*) if [ -t 1 ] && [ -z "${{TERMI_THEME_HOOKED-}}" ] && [ -x {run} ]; then '
                     f"export TERMI_THEME_HOOKED=1; {run} hook; fi ;; esac")
    if settings.get("prompt"):
        prompt = shlex.quote(str(USER_DIR / f"prompt.{kind}"))
        lines.append(f"[ -r {prompt} ] && . {prompt}")
    return lines + [RC_END]


def strip_block(text):
    return re.sub(rf"\n*{re.escape(RC_START)}.*?{re.escape(RC_END)}\n?", "\n", text, flags=re.S)


def sync_shell(settings):
    """Writes or removes the termi-theme block in ~/.bashrc and ~/.zshrc."""
    wanted = settings.get("splash") or settings.get("prompt") or settings.get("auto")
    if settings.get("prompt"):
        USER_DIR.mkdir(parents=True, exist_ok=True)
        (USER_DIR / "prompt.bash").write_text(PROMPT_BASH)
        (USER_DIR / "prompt.zsh").write_text(PROMPT_ZSH)
    else:
        for kind in ("bash", "zsh"):
            (USER_DIR / f"prompt.{kind}").unlink(missing_ok=True)
    changed = []
    for path, kind in rc_files():
        old = path.read_text() if path.exists() else ""
        new = strip_block(old).rstrip("\n") if RC_START in old else old.rstrip("\n")
        if wanted:
            new = (new + "\n\n" if new else "") + "\n".join(rc_block(kind, settings))
        new = new + "\n" if new else ""
        if new != old and (path.exists() or wanted):
            path.write_text(new)
            changed.append("~/" + path.name)
    return changed


def run_hook():
    """Runs when an interactive shell starts: day/night switching, then the splash."""
    try:
        settings = load_settings()
        if settings.get("auto"):
            want = auto_choice(settings["auto"])
            themes = load_themes()
            if want in themes and want != current_theme():
                apply_theme(want, themes)
        if settings.get("splash") and sys.stdout.isatty():
            import termi_tui
            termi_tui.splash(quick=True)
    except Exception as error:   # never break shell startup
        warn(f"hook: {error}")
    return 0


# --- completion -------------------------------------------------------------

COMMANDS = ("list", "apply", "install", "preview", "random", "reset", "export", "create", "import",
            "splash", "prompt", "auto", "snake", "doctor", "completion", "help")

COMPLETION = {
    "bash": r"""# bash completion for termi-theme
_termi_theme() {
    local cur=${COMP_WORDS[COMP_CWORD]} cmd=${COMP_WORDS[1]-}
    if ((COMP_CWORD == 1)); then
        COMPREPLY=($(compgen -W "@COMMANDS@ --version" -- "$cur")); return
    fi
    case $cmd in
        apply | install | preview)
            ((COMP_CWORD == 2)) && COMPREPLY=($(compgen -W "$(termi-theme names 2>/dev/null)" -- "$cur")) ;;
        export)
            if ((COMP_CWORD == 2)); then COMPREPLY=($(compgen -W "$(termi-theme names 2>/dev/null)" -- "$cur"))
            elif ((COMP_CWORD == 3)); then COMPREPLY=($(compgen -W "@FORMATS@" -- "$cur")); fi ;;
        create)
            if ((COMP_CWORD == 3)); then COMPREPLY=($(compgen -W "--from" -- "$cur"))
            elif ((COMP_CWORD == 4)); then COMPREPLY=($(compgen -W "$(termi-theme names 2>/dev/null)" -- "$cur")); fi ;;
        import) COMPREPLY=($(compgen -f -- "$cur")) ;;
        splash) COMPREPLY=($(compgen -W "on off --quick" -- "$cur")) ;;
        prompt) COMPREPLY=($(compgen -W "on off" -- "$cur")) ;;
        auto) COMPREPLY=($(compgen -W "off --day-start --night-start $(termi-theme names 2>/dev/null)" -- "$cur")) ;;
        completion) COMPREPLY=($(compgen -W "bash zsh fish" -- "$cur")) ;;
    esac
}
complete -F _termi_theme termi-theme
""",
    "zsh": r"""#compdef termi-theme
# zsh completion for termi-theme
_termi_theme() {
    local -a commands themes
    commands=(@COMMANDS@)
    themes=(${(f)"$(termi-theme names 2>/dev/null)"})
    if (( CURRENT == 2 )); then _describe 'command' commands; return; fi
    case $words[2] in
        apply|install|preview) (( CURRENT == 3 )) && _describe 'theme' themes ;;
        export) if (( CURRENT == 3 )); then _describe 'theme' themes
                elif (( CURRENT == 4 )); then _values 'format' @FORMATS@; fi ;;
        import) _files ;;
        splash) _values 'option' on off --quick ;;
        prompt) _values 'option' on off ;;
        auto) themes+=(off); _describe 'theme' themes ;;
        completion) _values 'shell' bash zsh fish ;;
    esac
}
_termi_theme "$@"
""",
    "fish": r"""# fish completion for termi-theme
set -l cmds @COMMANDS@
complete -c termi-theme -f
complete -c termi-theme -n "not __fish_seen_subcommand_from $cmds" -a "$cmds"
complete -c termi-theme -n "__fish_seen_subcommand_from apply install preview export auto create" -a "(termi-theme names 2>/dev/null)"
complete -c termi-theme -n "__fish_seen_subcommand_from export" -a "@FORMATS@"
complete -c termi-theme -n "__fish_seen_subcommand_from splash" -a "on off --quick"
complete -c termi-theme -n "__fish_seen_subcommand_from prompt" -a "on off"
complete -c termi-theme -n "__fish_seen_subcommand_from auto" -a "off"
complete -c termi-theme -n "__fish_seen_subcommand_from completion" -a "bash zsh fish"
complete -c termi-theme -n "__fish_seen_subcommand_from import" -F
""",
}


def completion(shell):
    return COMPLETION[shell].replace("@COMMANDS@", " ".join(COMMANDS)).replace("@FORMATS@", " ".join(FORMATS))


# --- commands ---------------------------------------------------------------

HELP = f"""termi-theme {VERSION}: hacker-grade terminal themes
Usage: termi-theme [command]

  (no command)              live menu, drawn in the theme you highlight
  list                      show all themes
  apply <theme>             apply a theme (quiet, for scripts)
  install <theme>           apply it with its boot screen and install sequence
  preview <theme>           show how a theme looks, without applying it
  random                    apply a random theme
  reset                     restore your original colors
  export <theme> <format>   print a theme for another terminal: kitty, alacritty,
                            konsole, xfce4, windows-terminal, wezterm, iterm2,
                            vscode, xresources, termux
  create <name> [--from <theme>]   start your own theme
  import <file>             add a theme file or a Windows Terminal scheme
  splash [--quick]          play your theme's boot screen
  splash on|off             play it whenever a terminal opens
  prompt on|off             Kali-style hacker prompt for bash and zsh
  auto <day> <night> [--day-start 07:00] [--night-start 19:00]
  auto off                  switch themes with the time of day
  snake                     play snake in your theme's colors
  doctor                    show what termi-theme found and changed
  completion bash|zsh|fish  print a shell completion script
  help, --version

Supports QTerminal, GNOME Terminal, Kitty, Alacritty, Konsole and Xfce Terminal.
No root, no network: every change stays in your home folder, and
'termi-theme reset' undoes it.  {REPO}"""


def swatch(theme, cells=None):
    colors = [theme["bg"], theme["fg"], *theme["palette"][1:7]] if cells is None else cells
    return "".join("\033[48;2;{};{};{}m  ".format(*rgb(c)) for c in colors) + "\033[0m"


def cmd_list(themes):
    current, color = current_theme(), sys.stdout.isatty()
    for name, theme in themes.items():
        mark = "*" if name == current else " "
        tag = " (yours)" if theme.get("user") else ""
        print(f"{mark} {name:<12} {swatch(theme) + '  ' if color else ''}{theme['about']}{tag}")


def say(lines, code):
    for line in lines:
        print(line, file=sys.stderr if line.startswith("Could not") else sys.stdout)
    return code


def cmd_doctor(themes):
    settings = load_settings()
    mine = sum(1 for theme in themes.values() if theme.get("user"))
    print(f"termi-theme {VERSION}  (Python {sys.version.split()[0]}, files in {HERE})")
    print(f"themes:          {len(themes)}, {mine} of them yours (in {USER_THEMES})")
    print(f"current theme:   {current_theme() or 'none applied'}")
    for _, label, binary, _, _ in TARGETS:
        path = shutil.which(binary)
        print(f"{label + ':':<17}{'found at ' + path if path else 'not installed'}")
    print(f"backup:          {BACKUP if BACKUP.exists() else 'none (nothing to reset)'}")
    print(f"splash:          {'on' if settings['splash'] else 'off'}")
    print(f"prompt:          {'on' if settings['prompt'] else 'off'}")
    auto = settings.get("auto")
    print("auto:            " + (f"{auto['day']} from {auto['day_start']}, {auto['night']} from "
                                 f"{auto['night_start']}" if auto else "off"))
    for path, _ in rc_files():
        has = path.exists() and RC_START in path.read_text()
        print(f"{'~/' + path.name + ':':<17}{'has the termi-theme block' if has else 'untouched'}")
    print(f"TERM:            {os.environ.get('TERM', '?')}, COLORTERM={os.environ.get('COLORTERM', '?')}")
    return 0


def set_feature(key, value):
    settings = load_settings()
    settings[key] = value
    save_settings(settings)
    return sync_shell(settings)


def build_parser(themes):
    parser = argparse.ArgumentParser(prog="termi-theme", add_help=False)
    sub = parser.add_subparsers(dest="command", required=True)
    for simple in ("list", "names", "random", "reset", "snake", "doctor", "hook"):
        sub.add_parser(simple)
    for needs_theme in ("apply", "install", "preview"):
        sub.add_parser(needs_theme).add_argument("theme", choices=themes)
    export = sub.add_parser("export")
    export.add_argument("theme", choices=themes)
    export.add_argument("format", choices=FORMATS)
    create = sub.add_parser("create")
    create.add_argument("name")
    create.add_argument("--from", dest="base", default="hackers-pub", choices=themes)
    sub.add_parser("import").add_argument("file", type=Path)
    splash = sub.add_parser("splash")
    splash.add_argument("state", nargs="?", choices=("on", "off"))
    splash.add_argument("--quick", action="store_true")
    sub.add_parser("prompt").add_argument("state", choices=("on", "off"))
    auto = sub.add_parser("auto")
    auto.add_argument("themes", nargs="+")
    auto.add_argument("--day-start", default="07:00")
    auto.add_argument("--night-start", default="19:00")
    sub.add_parser("completion").add_argument("shell", choices=sorted(COMPLETION))
    return parser


def main(argv=None):
    argv = sys.argv[1:] if argv is None else argv
    fx = "--no-fx" not in argv
    argv = [arg for arg in argv if arg != "--no-fx"]
    if not argv or argv[0] == "menu":
        import termi_tui
        return termi_tui.menu(fx=fx)
    if argv[0] in ("help", "-h", "--help"):
        print(HELP)
        return 0
    if argv[0] in ("--version", "-V", "version"):
        print(f"termi-theme {VERSION}")
        return 0
    themes = load_themes()
    args = build_parser(themes).parse_args(argv)
    command = args.command

    changes = ("apply", "install", "random", "reset", "create", "import", "prompt", "auto")
    if (command in changes or getattr(args, "state", None)) and os.environ.get("SUDO_USER"):
        warn("run it without sudo: colors are a per-user setting.")
        return 1
    if command == "names":
        print("\n".join(themes))
        return 0
    if command == "list":
        cmd_list(themes)
        return 0
    if command == "apply":
        return say(*apply_theme(args.theme, themes))
    if command == "install":
        if fx and sys.stdout.isatty() and load_settings().get("fx", True):
            import termi_tui
            return termi_tui.install(args.theme, themes)
        return say(*apply_theme(args.theme, themes))
    if command == "random":
        return say(*apply_theme(pick_random(themes), themes))
    if command == "reset":
        return say(*reset_all())
    if command == "export":
        sys.stdout.write(export_theme(args.theme, themes[args.theme], args.format))
        return 0
    if command == "create":
        if args.name in load_themes(user=False):
            raise ValueError(f"'{args.name}' is a built-in theme; pick another name")
        if not NAME.match(args.name):
            raise ValueError("use 1-20 lowercase letters, digits and dashes for the name")
        if (USER_THEMES / f"{args.name}.json").exists():
            raise ValueError(f"you already have a theme called '{args.name}'")
        path = save_user_theme(args.name, dict(themes[args.base], about=f"My take on {args.base}"))
        print(f"Created {path}\nEdit its colors, then try it: termi-theme preview {args.name}")
        return 0
    if command == "import":
        name, theme = convert_scheme(json.loads(args.file.read_text(encoding="utf-8")), args.file.stem)
        if name in load_themes(user=False):
            raise ValueError(f"'{name}' is a built-in theme name; rename the theme in the file")
        path = save_user_theme(name, theme)
        print(f"Imported '{name}' to {path}\nTry it: termi-theme preview {name}")
        return 0
    if command == "preview":
        import termi_tui
        return termi_tui.preview(args.theme, themes[args.theme])
    if command == "snake":
        import termi_tui
        return termi_tui.snake()
    if command == "splash":
        if args.state:
            changed = set_feature("splash", args.state == "on")
            print(f"Splash {args.state}." + (f" Updated {', '.join(changed)}." if changed else ""))
            return 0
        import termi_tui
        return termi_tui.splash(quick=args.quick)
    if command == "prompt":
        changed = set_feature("prompt", args.state == "on")
        where = f" Updated {', '.join(changed)}; open a new terminal to see it." if changed else ""
        print(f"Hacker prompt {args.state}.{where}")
        return 0
    if command == "auto":
        if args.themes == ["off"]:
            set_feature("auto", None)
            print("Day/night switching off.")
            return 0
        if len(args.themes) != 2 or any(name not in themes for name in args.themes):
            raise ValueError(f"use: termi-theme auto <day theme> <night theme>; themes: {', '.join(themes)}")
        parse_clock(args.day_start)
        parse_clock(args.night_start)
        auto = {"day": args.themes[0], "night": args.themes[1],
                "day_start": args.day_start, "night_start": args.night_start}
        set_feature("auto", auto)
        print(f"{auto['day']} from {auto['day_start']}, {auto['night']} from {auto['night_start']}; "
              "checked whenever a terminal opens.")
        return say(*apply_theme(auto_choice(auto), themes))
    if command == "hook":
        return run_hook()
    if command == "doctor":
        return cmd_doctor(themes)
    if command == "completion":
        sys.stdout.write(completion(args.shell))
        return 0
    return 2


if __name__ == "__main__":
    sys.modules.setdefault("termi_theme", sys.modules[__name__])   # one copy for termi_tui
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        sys.exit(130)
    except (OSError, RuntimeError, ValueError) as error:
        sys.exit(f"termi-theme: {error}")
