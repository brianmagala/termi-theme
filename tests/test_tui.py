"""Tests for the live menu's parts: key parsing, the canvas, the snake, the
snake game, the Game of Life glider, the theme colors and the install sequence."""
import os
import random
import sys
import tempfile
import time
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))

import termi_tui as tui  # noqa: E402


class Keys(unittest.TestCase):
    def test_parse(self):
        self.assertEqual(tui.parse_keys("\x1b[A\x1b[Bq"), ["up", "down", "q"])
        self.assertEqual(tui.parse_keys("\x1bOC\r"), ["right", "enter"])
        self.assertEqual(tui.parse_keys("\x1b"), ["esc"])
        self.assertEqual(tui.parse_keys("\x1b[<0;10;19M\x1b[<0;10;19m"),
                         [("mouse", 0, 18, 9, True), ("mouse", 0, 18, 9, False)])
        self.assertEqual(tui.parse_keys("\x1b[5~\x1b[99Z"), ["pgup", "?"])


class CanvasTest(unittest.TestCase):
    def capture(self, canvas):
        written = []
        original = tui.write
        tui.write = written.append
        try:
            canvas.flush()
        finally:
            tui.write = original
        return "".join(written)

    def test_only_changes_are_sent(self):
        cv = tui.Canvas(3, 10)
        cv.put(1, 2, "hello", tui.look.text)
        self.assertIn("hello", self.capture(cv))
        cv.clear()
        cv.put(1, 2, "hello", tui.look.text)
        self.assertEqual(self.capture(cv), "")
        cv.clear()
        cv.put(1, 2, "help!", tui.look.text)
        out = self.capture(cv)
        self.assertIn("p!", out)
        self.assertNotIn("hel", out)

    def test_wide_characters(self):
        cv = tui.Canvas(1, 10)
        end = cv.put(0, 0, "a㉿b", tui.look.text)
        self.assertEqual(end, 4)
        self.assertEqual(cv.ch[0][:4], ["a", "㉿", tui.TAIL, "b"])
        cv.put(0, 2, "x", tui.look.text)          # over the right half: the left half goes too
        self.assertEqual(cv.ch[0][:3], ["a", " ", "x"])
        self.assertEqual(cv.put(0, 8, "㉿㉿", tui.look.text), 10)
        self.assertEqual(cv.ch[0][8:], ["㉿", tui.TAIL])


class SnakeTest(unittest.TestCase):
    def test_plays_safely(self):
        for w, h in ((38, 5), (12, 3), (60, 8)):
            random.seed(0)    # about 3% of random games on the tiny board score too low
            snake = tui.Snake(w, h)
            best = 0
            for _ in range(3000):
                snake.step()
                body = list(snake.body)
                self.assertEqual(len(body), len(set(body)))
                for r, c in body:
                    self.assertTrue(0 <= r < snake.h and 0 <= c < snake.w)
                self.assertLessEqual(len(body), snake.max_len)
                best = max(best, snake.score)
            self.assertGreater(best, 5, (w, h))


class GameTest(unittest.TestCase):
    def test_steering_growing_and_dying(self):
        game = tui.Game(10, 8)
        game.food = (0, 0)
        before = list(game.body)
        game.step()
        self.assertEqual(list(game.body), before)          # waits for the player
        game.steer((0, -1))
        self.assertEqual(game.state, "ready")              # cannot start backwards
        game.steer((0, 1))
        game.food = (4, 4)
        game.step()
        self.assertEqual((game.score, len(game.body), game.body[0]), (1, 4, (4, 4)))
        game.food = (0, 0)
        game.steer((-1, 0))
        game.steer((0, -1))                                # both turns are kept, in order
        game.steer((1, 0))                                 # a third is dropped
        game.step()
        self.assertEqual(game.body[0], (3, 4))
        game.step()
        self.assertEqual(game.body[0], (3, 3))
        for _ in range(4):
            game.step()
        self.assertEqual(game.state, "over")               # the left wall
        self.assertEqual(len(game.body), 4)
        game.reset()
        self.assertEqual((game.state, game.score, game.dying), ("ready", 0, 0))

    def test_own_body_and_tail(self):
        game = tui.Game(10, 8)
        game.state, game.food = "playing", (7, 9)
        square = [(2, 2), (2, 3), (3, 3), (3, 2)]          # the head follows its own tail
        game.body, game.heading = tui.deque(square), (1, 0)
        game.step()
        self.assertEqual((game.state, game.body[0]), ("playing", (3, 2)))
        game.body = tui.deque([(2, 2), (2, 3), (3, 3), (3, 2), (3, 1)])
        game.step()
        self.assertEqual(game.state, "over")

    def test_pause_and_speed(self):
        game = tui.Game(10, 8)
        game.steer((0, 1))
        game.pause()
        body = list(game.body)
        game.step()
        self.assertEqual((game.state, list(game.body)), ("paused", body))
        game.pause()
        self.assertEqual(game.state, "playing")
        slow, game.score = game.delay, 100
        self.assertLess(game.delay, slow)
        self.assertGreater(game.delay, 0.05)


class LookTest(unittest.TestCase):
    def tearDown(self):
        tui.wear(tui.engine.load_themes(user=False)[tui.DEFAULT_THEME])

    def test_every_theme_has_its_own_boot_screen(self):
        seen = set()
        for name, theme in tui.engine.load_themes(user=False).items():
            tui.wear(theme)
            for rows, cols in ((12, 56), (24, 80), (30, 100)):
                cv, boot = tui.Canvas(rows, cols), tui.Boot(intro=name)
                for t in (0.0, 0.5, 1.0, boot.end):
                    cv.clear()
                    boot.draw(cv, 1, 1, rows - 2, cols - 2, t)
                self.assertIn("LOADING" if rows == 12 else "COMPLETE", "".join(map("".join, cv.ch)), (name, rows))
            styles = {style for row in cv.st for style in row}
            background = "48;2;{};{};{}".format(*tui.engine.rgb(theme["bg"]))
            self.assertTrue(all(style.endswith(background) for style in styles), name)
            seen.add(tui.look.accent)
        self.assertEqual(len(seen), 10)


class MenuTest(unittest.TestCase):
    def setUp(self):
        self.size = (24, 80)
        self.original = tui.term_size, tui.write, tui.engine.detected_terminals
        tui.term_size, tui.write = lambda: self.size, lambda text: None
        tui.engine.detected_terminals = lambda: ["QTerminal", "Kitty"]

    def tearDown(self):
        tui.term_size, tui.write, tui.engine.detected_terminals = self.original
        tui.wear(tui.engine.load_themes(user=False)[tui.DEFAULT_THEME])

    def screen(self, menu, size):
        self.size = size
        menu.layout()
        for step in range(4):
            menu.tick(0.0)
            menu.draw(2.0 + step)
        return ["".join(char for char in row if char != tui.TAIL) for row in menu.cv.ch]

    def test_every_size(self):
        menu = tui.LiveMenu(None, False)
        for rows in (16, 17, 19, 20, 23, 24, 27, 30, 44, 60):
            for cols in (60, 69, 73, 74, 79, 80, 104, 135, 136, 157, 220):
                lines = self.screen(menu, (rows, cols))
                text = "\n".join(lines)
                for expected in ("THEMES", "PREVIEW", "matrix", "prism", "quit", "ONLINE"):
                    self.assertIn(expected, text, (rows, cols))
                self.assertTrue(all(line[0] == line[-1] == "$" for line in lines), (rows, cols))
                self.assertEqual("TERMI-THEME" in text, rows < 24 or cols < 80, (rows, cols))
                self.assertEqual("SYSTEM" in text, cols >= 136, (rows, cols))

    def test_too_small_and_back(self):
        menu = tui.LiveMenu(None, False)
        for size in ((15, 100), (40, 59)):
            self.assertIn("60×16 or more", "\n".join(self.screen(menu, size)))
            self.assertTrue(menu.handle("x"))              # nothing is installed by accident
            self.assertFalse(menu.handle("q"))
        self.assertIn("THEMES", "\n".join(self.screen(menu, (16, 60))))

    def test_preview_grows_with_the_window(self):
        theme = tui.engine.load_themes(user=False)["prism"]
        for height in range(1, 50):
            self.assertLessEqual(len(tui.preview_lines(theme, "user", "host", height)), height)
        tall = "".join(text for line in tui.preview_lines(theme, "user", "host", 40) for text, _ in line)
        for expected in ("probe.py", "git diff", "auth.log"):
            self.assertIn(expected, tall)

    def test_long_names_stay_apart(self):
        names = [f"my-very-long-theme-{n}" for n in range(1, 10)]        # 20 letters, the longest allowed
        for width in (13, 14, 20):
            short = [tui.short_name(name, width) for name in names]
            self.assertEqual({len(name) for name in short}, {width})
            self.assertEqual(len(set(short)), len(names))
        self.assertEqual(tui.short_name("prism", 13), "prism        ")
        menu = tui.LiveMenu(None, False)
        menu.names[1] = names[0]
        menu.themes[names[0]] = menu.themes["prism"]
        for size, expected in (((16, 60), "my-very-…me-1 "), ((24, 80), "my-very-…me-1 "), ((30, 120), names[0])):
            self.assertIn(expected, "\n".join(self.screen(menu, size)), size)

    def test_number_keys(self):
        menu = tui.LiveMenu(None, False)
        menu.names, picked = [f"theme-{n}" for n in range(1, 13)], []
        menu.themes = dict.fromkeys(menu.names, menu.themes["prism"])
        menu.install = picked.append
        text = "\n".join(self.screen(menu, (30, 100)))
        self.assertIn("9 theme-9 ", text)
        self.assertIn("0 theme-10 ", text)
        for key in "190":
            menu.handle(key)
        self.assertEqual(picked, [0, 8, 9])               # 0 is the tenth, not the last
        del menu.names[9:]
        menu.handle("0")
        self.assertEqual(len(picked), 3)

    def test_every_theme_is_readable(self):
        for name, theme in tui.engine.load_themes(user=False).items():
            for i, color in enumerate([theme["fg"], theme["cursor"], *theme["palette"]], -2):
                if i != 0:                            # palette 0 is black, for backgrounds
                    least = 2.7 if i == 8 else 5      # palette 8 is for dimmed text
                    self.assertGreaterEqual(tui.contrast(theme["bg"], color), least, (name, i))

    def test_contrast(self):
        self.assertAlmostEqual(tui.contrast("#000000", "#ffffff"), 21)
        self.assertAlmostEqual(tui.contrast("#777777", "#777777"), 1)


class LifeTest(unittest.TestCase):
    def test_glider_travels(self):
        life = tui.Life(10)
        start = set(life.cells)
        for _ in range(4):
            life.step()
        self.assertEqual(life.cells, {((r + 1) % 10, (c + 1) % 10) for r, c in start})


class InstallScript(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp()
        self.calls = []
        self.original = (tui.engine.apply_theme, tui.engine.detected_terminals, tui.engine.osc_apply)
        tui.engine.apply_theme = lambda name, themes, window: (self.calls.append(name) or
                                                              ([f"Theme '{name}' applied to QTerminal."], 0))
        tui.engine.detected_terminals = lambda: ["QTerminal"]
        tui.engine.osc_apply = lambda theme: False

    def tearDown(self):
        tui.engine.apply_theme, tui.engine.detected_terminals, tui.engine.osc_apply = self.original

    def test_runs_and_applies_once(self):
        themes = tui.engine.load_themes(user=False)
        console = tui.Console(tui.install_script("prism", themes))
        console.fast = True
        deadline = time.monotonic() + 10
        while not console.done and time.monotonic() < deadline:
            console.pump(time.monotonic())
            time.sleep(0.01)
        self.assertTrue(console.done)
        self.assertEqual(self.calls, ["prism"])
        self.assertEqual(console.result, ([f"Theme 'prism' applied to QTerminal."], 0))
        text = "\n".join("".join(seg[0] for seg in payload) for kind, payload, _ in console.lines if kind == "text")
        for expected in ("termi-theme update", "termi-theme install prism", "Reading package lists... Done",
                         "termi-palette-prism termi-target-qterminal", "Setting up termi-target-qterminal",
                         "termi://"):
            self.assertIn(expected, text)
        self.assertNotIn("http://", text)                  # nothing pretends to be a real download
        self.assertIn(("art", 0), [(kind, payload) for kind, payload, _ in console.lines])


if __name__ == "__main__":
    unittest.main()
