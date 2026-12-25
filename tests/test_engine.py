"""Tests for the engine: themes, every terminal target, backup and reset,
export formats, shell integration. Each test runs in a throwaway home with
fake terminal programs, so nothing on the machine is touched."""
import datetime
import importlib
import json
import os
import plistlib
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

FAKES = {
    "qterminal": "echo 'qterminal 2.0.0'",
    "kitty": "echo 'kitty 0.35.2'",
    "alacritty": "echo 'alacritty 0.15.1'",
    "konsole": "echo 'konsole 24.02'",
    "xfce4-terminal": "echo 'xfce4-terminal 0.8.10 (Xfce 4.16)'",
}


class Sandbox(unittest.TestCase):
    """A fresh home, config folders and PATH for every test."""

    terminals = tuple(FAKES)

    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="termi-theme-test-"))
        self.home = self.tmp / "home"
        self.bin = self.tmp / "bin"
        self.bin.mkdir()
        for name in self.terminals:
            path = self.bin / name
            path.write_text(f"#!/bin/sh\n{FAKES[name]}\n")
            path.chmod(0o755)
        self.env = {
            "HOME": str(self.home),
            "XDG_CONFIG_HOME": str(self.home / ".config"),
            "XDG_DATA_HOME": str(self.home / ".local/share"),
            "XDG_STATE_HOME": str(self.home / ".local/state"),
            "PATH": str(self.bin),
            "SHELL": "/bin/bash",
        }
        self.saved_env = {key: os.environ.get(key) for key in self.env}
        os.environ.update(self.env)
        os.environ.pop("SUDO_USER", None)
        import termi_theme
        self.tt = importlib.reload(termi_theme)

    def tearDown(self):
        for key, value in self.saved_env.items():
            if value is None:
                os.environ.pop(key, None)
            else:
                os.environ[key] = value
        shutil.rmtree(self.tmp)

    def write(self, relative, text):
        path = self.home / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
        return path

    def snapshot(self):
        return {str(p.relative_to(self.home)): p.read_bytes()
                for p in sorted(self.home.rglob("*")) if p.is_file()}


class Themes(Sandbox):
    def test_builtin_themes(self):
        themes = self.tt.load_themes()
        self.assertEqual(list(themes)[:13], ["matrix", "ghost", "bloodmoon", "cyberpunk", "amber",
                                           "hackers-pub", "prism", "synthwave", "ice", "toxic",
                                           "heist", "blackout", "aurora"])
        for theme in themes.values():
            self.assertEqual(len(theme["palette"]), 16)
        self.assertEqual(themes["prism"]["cursor"], "#ff3df2")

    def test_validation(self):
        good = {"bg": "#000000", "fg": "#ffffff", "palette": ["#123456"] * 16}
        self.tt.check_theme("ok-name", good)
        for name in ("Bad", "-x", "x" * 21, "", None):
            with self.assertRaises(ValueError):
                self.tt.check_theme(name, good)
        for broken in ({**good, "bg": "#fff"}, {**good, "palette": ["#123456"] * 15},
                       {**good, "fg": "red"}, {**good, "palette": None}):
            with self.assertRaises(ValueError):
                self.tt.check_theme("ok", broken)

    def test_user_themes_and_bad_files(self):
        folder = self.home / ".config/termi-theme/themes"
        folder.mkdir(parents=True)
        (folder / "mine.json").write_text(json.dumps({"bg": "#010203", "fg": "#ffffff", "palette": ["#00ff00"] * 16}))
        (folder / "broken.json").write_text("{not json")
        (folder / "matrix.json").write_text(json.dumps({"bg": "#010203", "fg": "#ffffff", "palette": ["#00ff00"] * 16}))
        themes = self.tt.load_themes()
        self.assertTrue(themes["mine"]["user"])
        self.assertNotIn("broken", themes)
        self.assertNotEqual(themes["matrix"]["bg"], "#010203")   # built-ins cannot be replaced

    def test_import_windows_terminal_scheme(self):
        names = ("black", "red", "green", "yellow", "blue", "purple", "cyan", "white")
        scheme = {"name": "Night Owl", "background": "#011627", "foreground": "#d6deeb"}
        scheme.update({key: "#112233" for key in names})
        scheme.update({"bright" + key.capitalize(): "#445566" for key in names})
        name, theme = self.tt.convert_scheme(scheme, "file")
        self.assertEqual(name, "night-owl")
        self.assertEqual(theme["palette"][:2], ["#112233", "#112233"])
        self.assertEqual(theme["palette"][8], "#445566")


class Targets(Sandbox):
    def originals(self):
        self.write(".config/qterminal.org/qterminal.ini",
                   "[General]\nfontFamily=Fira Code\ncolorScheme=Linux\n\n[MainWindow]\nsize=@Size(800 600)\n")
        self.write(".config/kitty/kitty.conf", "font_size 12\n")
        self.write(".config/alacritty/alacritty.toml",
                   '[general]\nimport = ["~/.config/alacritty/other.toml"]\n\n[font]\nsize = 11\n')
        self.write(".config/konsolerc", "[Desktop Entry]\nDefaultProfile=Mine.profile\n")
        self.write(".local/share/konsole/Mine.profile", "[Appearance]\nColorScheme=Breeze\n\n[General]\nName=Mine\n")
        self.write(".config/xfce4/terminal/terminalrc", "[Configuration]\nFontName=Monospace 12\nColorForeground=#ffffff\n")

    def test_apply_reaches_every_terminal(self):
        self.originals()
        lines, code = self.tt.apply_theme("prism", window=False)
        self.assertEqual(code, 0, lines)
        self.assertIn("QTerminal, Kitty, Alacritty, Konsole and Xfce Terminal", lines[0])
        ini = (self.home / ".config/qterminal.org/qterminal.ini").read_text()
        self.assertIn("TermiTheme-prism.colorscheme", ini)
        self.assertIn("include termi-theme.conf", (self.home / ".config/kitty/kitty.conf").read_text())
        toml = (self.home / ".config/alacritty/alacritty.toml").read_text()
        self.assertIn('"~/.config/alacritty/other.toml", "', toml)
        self.assertIn("ColorScheme=TermiTheme-prism", (self.home / ".local/share/konsole/Mine.profile").read_text())
        rc = (self.home / ".config/xfce4/terminal/terminalrc").read_text()
        self.assertIn("ColorBackground=#07060f", rc)
        self.assertEqual(self.tt.current_theme(), "prism")

    def test_reset_restores_every_byte(self):
        self.originals()
        before = self.snapshot()
        self.tt.apply_theme("prism", window=False)
        self.tt.apply_theme("matrix", window=False)     # the first originals are kept
        lines, code = self.tt.reset_all(window=False)
        self.assertEqual(code, 0, lines)
        self.assertEqual(self.snapshot(), before)
        self.assertFalse(self.tt.BACKUP.exists())

    def test_reset_removes_what_it_created(self):
        self.tt.apply_theme("ghost", window=False)
        self.assertTrue(self.snapshot())
        self.tt.reset_all(window=False)
        self.assertEqual(self.snapshot(), {})

    def test_reset_with_nothing_applied(self):
        lines, code = self.tt.reset_all(window=False)
        self.assertEqual((code, lines[0][:7]), (0, "Nothing"))

    def test_version1_backup_still_resets(self):
        self.originals()
        before = self.snapshot()
        self.tt.qt_apply("amber", self.tt.load_themes()["amber"])
        backup = json.loads(self.tt.BACKUP.read_text())
        self.assertEqual(backup, {"qterminal": "Linux"})          # what 1.x wrote
        self.assertEqual(self.tt.current_theme(), "amber")       # read from the scheme name
        self.tt.reset_all(window=False)
        self.assertEqual(self.snapshot(), before)

    def test_alacritty_yml_is_refused(self):
        self.write(".config/alacritty/alacritty.yml", "font:\n  size: 11\n")
        lines, code = self.tt.apply_theme("amber", window=False)
        self.assertEqual(code, 1)
        self.assertTrue(any("alacritty.yml" in line for line in lines))
        self.assertFalse((self.home / ".config/alacritty/alacritty.toml").exists())

    def test_ini_set_keeps_order(self):
        path = self.write("x.ini", "[A]\none=1\ntwo=2\n\n[B]\nthree=3\n")
        self.tt.ini_set(path, "A", "one", "9")
        self.tt.ini_set(path, "B", "four", "4")
        self.tt.ini_set(path, "C", "five", "5")
        self.assertEqual(path.read_text(), "[A]\none=9\ntwo=2\n\n[B]\nthree=3\nfour=4\n\n[C]\nfive=5\n")
        self.tt.ini_set(path, "B", "four", None)
        self.assertEqual(self.tt.ini_get(path, "B", "three"), "3")
        self.assertIsNone(self.tt.ini_get(path, "B", "four"))


class NoTerminal(Sandbox):
    terminals = ()

    def test_nothing_to_theme(self):
        lines, code = self.tt.apply_theme("matrix", window=False)
        self.assertEqual(code, 1)
        self.assertIn("No supported terminal", lines[-1])


class Export(Sandbox):
    def test_every_format(self):
        theme = self.tt.load_themes()["prism"]
        for fmt in self.tt.FORMATS:
            text = self.tt.export_theme("prism", theme, fmt)
            red = {"konsole": "255,51,102", "iterm2": "<real>0.200000</real>"}.get(fmt, "ff3366")
            self.assertIn(red, text.lower(), fmt)
        json.loads(self.tt.export_theme("prism", theme, "windows-terminal"))
        json.loads(self.tt.export_theme("prism", theme, "vscode"))
        plist = plistlib.loads(self.tt.export_theme("prism", theme, "iterm2").encode())
        self.assertIn("Ansi 15 Color", plist)
        try:
            import tomllib
        except ImportError:
            return
        self.assertEqual(len(tomllib.loads(self.tt.export_theme("prism", theme, "wezterm"))["colors"]["ansi"]), 8)
        self.assertIn("bright", tomllib.loads(self.tt.export_theme("prism", theme, "alacritty"))["colors"])


class Schedule(Sandbox):
    def test_day_and_night(self):
        auto = {"day": "amber", "night": "matrix", "day_start": "07:00", "night_start": "19:00"}
        at = lambda h, m: datetime.datetime(2026, 1, 1, h, m)
        self.assertEqual(self.tt.auto_choice(auto, at(7, 0)), "amber")
        self.assertEqual(self.tt.auto_choice(auto, at(18, 59)), "amber")
        self.assertEqual(self.tt.auto_choice(auto, at(19, 0)), "matrix")
        self.assertEqual(self.tt.auto_choice(auto, at(3, 0)), "matrix")
        late = dict(auto, day_start="20:00", night_start="02:00")     # the 'day' wraps past midnight
        self.assertEqual(self.tt.auto_choice(late, at(23, 0)), "amber")
        self.assertEqual(self.tt.auto_choice(late, at(1, 59)), "amber")
        self.assertEqual(self.tt.auto_choice(late, at(12, 0)), "matrix")
        with self.assertRaises(ValueError):
            self.tt.parse_clock("24:00")


class Shell(Sandbox):
    def test_blocks_come_and_go(self):
        bashrc = self.write(".bashrc", "# mine\nalias ll='ls -l'\n")
        zshrc = self.write(".zshrc", "export EDITOR=vim\n")
        before = self.snapshot()
        self.tt.set_feature("prompt", True)
        self.tt.set_feature("splash", True)
        text = bashrc.read_text()
        self.assertIn(self.tt.RC_START, text)
        self.assertIn("prompt.bash", text)
        self.assertIn("prompt.zsh", zshrc.read_text())
        self.assertEqual(text.count(self.tt.RC_START), 1)
        if shutil.which("bash", path="/bin:/usr/bin"):
            subprocess.run(["/bin/bash", "-n", str(bashrc)], check=True)
            subprocess.run(["/bin/bash", "-n", str(self.tt.USER_DIR / "prompt.bash")], check=True)
        self.tt.set_feature("prompt", False)
        self.tt.set_feature("splash", False)
        after = {k: v for k, v in self.snapshot().items() if not k.startswith(".config/termi-theme/")}
        self.assertEqual(after, before)

    def test_completion_lists_every_command(self):
        for shell in ("bash", "zsh", "fish"):
            text = self.tt.completion(shell)
            for command in self.tt.COMMANDS:
                self.assertIn(command, text, (shell, command))


class CommandLine(Sandbox):
    def run_cli(self, *args):
        # Only the fake terminals are on PATH: the real gsettings would change
        # the GNOME Terminal of whoever runs the tests, whatever HOME says.
        return subprocess.run([sys.executable, str(ROOT / "termi_theme.py"), *args],
                              capture_output=True, text=True, timeout=60)

    def test_basic_commands(self):
        self.assertIn("2.1.0", self.run_cli("--version").stdout)
        self.assertIn("prism", self.run_cli("names").stdout.split())
        listing = self.run_cli("list").stdout
        self.assertNotIn("\033", listing)                         # no colors when piped
        self.assertEqual(self.run_cli("apply", "nope").returncode, 2)
        result = self.run_cli("apply", "prism")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("* prism", self.run_cli("list").stdout)
        self.assertEqual(self.run_cli("reset").returncode, 0)

    def test_effects_are_part_of_the_themes(self):
        for gone in ("rain", "loading"):
            self.assertEqual(self.run_cli(gone).returncode, 2)
        self.assertEqual(self.run_cli("snake").returncode, 1)     # needs a terminal
        self.assertIn("TERMI-THEME", self.run_cli("splash").stdout)

    def test_snake_best_is_kept(self):
        self.assertEqual(self.tt.snake_best(), 0)
        self.tt.save_settings(dict(self.tt.load_settings(), splash=True))
        self.tt.save_snake_best(12)
        self.assertEqual(self.tt.snake_best(), 12)
        self.assertTrue(self.tt.load_settings()["splash"])        # other settings stay
        self.tt.SETTINGS.write_text("not json")
        self.tt.save_snake_best(20)
        self.assertEqual((self.tt.snake_best(), self.tt.SETTINGS.read_text()), (0, "not json"))

    def test_create_and_import(self):
        self.assertEqual(self.run_cli("create", "my-neon", "--from", "prism").returncode, 0)
        self.assertNotEqual(self.run_cli("create", "prism").returncode, 0)
        self.assertIn("my-neon", self.run_cli("names").stdout.split())

    def test_sudo_is_refused(self):
        env = dict(os.environ, SUDO_USER="someone")
        result = subprocess.run([sys.executable, str(ROOT / "termi_theme.py"), "apply", "prism"],
                                capture_output=True, text=True, env=env)
        self.assertEqual(result.returncode, 1)
        self.assertIn("without sudo", result.stderr)


if __name__ == "__main__":
    unittest.main()
