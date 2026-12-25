#!/usr/bin/env python3
"""termi-theme live menu and effects.

Everything is drawn on a cell canvas that is compared with what the terminal
already shows, so only changed cells are sent. That lets the $ border, the
logo, the Game of Life glider, the snake, the install sequence and the boot
screen all move at once without flicker. All of it is drawn in the colors of
one theme: see Look.
"""
import datetime
import getpass
import json
import os
import platform
import random
import re
import select
import signal
import socket
import sys
import termios
import threading
import time
import tty
import zlib
from collections import Counter, deque
from functools import lru_cache

import termi_theme as engine

ART = json.loads(engine.data_file("art.json").read_text(encoding="utf-8"))
VERSION = engine.VERSION
URL = "github.com/brianmagala/termi-theme"
FPS = 20

if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")


# --- colors: everything wears one theme ---------------------------------------

@lru_cache(maxsize=8192)
def tc(fg, bg, bold=False):
    """Truecolor style from two #rrggbb colors."""
    (r, g, b), (R, G, B) = engine.rgb(fg), engine.rgb(bg)
    return f"{'1;' if bold else ''}38;2;{r};{g};{b};48;2;{R};{G};{B}"


def ink(color, bold=False):
    """The escape code for a #rrggbb text color on the terminal's own background."""
    return "\033[0;{}38;2;{};{};{}m".format("1;" if bold else "", *engine.rgb(color))


def mix(a, b, part):
    """The color that lies part of the way from a to b."""
    return "#" + "".join(f"{round(x + (y - x) * part):02x}" for x, y in zip(engine.rgb(a), engine.rgb(b)))


def gradient(stops, n):
    out = []
    for i in range(n):
        at = i * (len(stops) - 1) / max(n - 1, 1)
        k = min(int(at), len(stops) - 2)
        out.append(mix(stops[k], stops[k + 1], at - k))
    return out


class Look:
    """Every style the menu, the boot screen and the snake are drawn with, made
    from one theme, so a theme looks like itself everywhere."""

    def __init__(self, theme):
        p, bg, fg = theme["palette"], theme["bg"], theme["fg"]
        self.bg, self.fg = bg, fg
        # The color people know the theme by: the first vivid one of these.
        self.accent = next((c for c in (theme["cursor"], fg, p[5])
                            if max(engine.rgb(c)) - min(engine.rgb(c)) >= 96), fg)
        self.second, self.red, self.white = p[6], p[9], p[15]

        def on(color, bold=False):
            return tc(color, bg, bold)

        self.text, self.soft = on(fg), on(mix(bg, fg, 0.85))
        self.dim, self.dark, self.shadow = (on(mix(bg, fg, part)) for part in (0.55, 0.24, 0.16))
        self.accent_n, self.accent_b = on(self.accent), on(self.accent, True)
        self.second_n, self.second_b = on(self.second), on(self.second, True)
        self.gold_n, self.gold_b = on(p[11]), on(p[11], True)
        self.white_b, self.red_b = on(self.white, True), on(self.red, True)
        self.magenta_b, self.blue_b = on(p[13], True), on(p[12], True)
        self.glint = on(mix(self.second, self.white, 0.6), True)
        self.logo_colors = gradient((self.second, self.accent), 6)
        self.logo = [on(color, True) for color in self.logo_colors]
        self.snake = [on(color) for color in
                      gradient((self.white, self.second, self.accent, mix(bg, self.accent, 0.35)), 12)]
        self.trail = [on(color, i < 6) for i, color in
                      enumerate(gradient((self.white, self.second, self.accent), TRAIL))]
        self.dollar = on(mix(bg, self.accent, 0.45))
        self.noise = [on(mix(bg, self.accent, part)) for part in (0.3, 0.45, 0.6)]
        # Rain falls behind other things, so it stays darker than they are.
        self.rain = [on(self.accent, True)] + [on(mix(bg, self.accent, part)) for part, rows in
                     ((0.55, 3), (0.42, 5), (0.32, 6), (0.22, 6), (0.14, 6)) for _ in range(rows)]
        self.glitch = (self.red, self.accent, self.second, self.white, p[13])
        # Game of Life cells: alive, just died, empty.
        self.life = (self.accent, mix(bg, self.accent, 0.35), mix(bg, fg, 0.08))
        self.chosen_bg = mix(bg, self.accent, 0.28)
        self.chrome_bg = mix(bg, fg, 0.18)

    def role(self, name):
        """The color of a part of the install sequence."""
        return {"accent": self.accent, "second": self.second, "red": self.red,
                "white": self.white}.get(name, self.fg)


TRAIL = 18                # length of the border's comets
NOISE = "01$#@%&*<>/\\|=+;:{}[]"
DEFAULT_THEME = "hackers-pub"
NUMBERS = "1234567890"    # the keys of the first ten themes
look = Look(engine.load_themes(user=False)[DEFAULT_THEME])


def wear(theme):
    """Draws everything from now on in this theme's colors."""
    global look
    look = Look(theme)


def wear_current():
    themes = engine.load_themes()
    wear(themes.get(engine.current_theme()) or themes[DEFAULT_THEME])


def term_size():
    try:
        size = os.get_terminal_size(sys.stdout.fileno())
        return size.lines, size.columns
    except OSError:
        return 0, 0


def write(text):
    sys.stdout.write(text)
    sys.stdout.flush()


def whoami():
    try:
        user = getpass.getuser()
    except (KeyError, OSError):
        user = "user"
    return user, socket.gethostname().split(".")[0] or "localhost"


# --- the terminal ------------------------------------------------------------

KEYS = {"[A": "up", "[B": "down", "[C": "right", "[D": "left", "OA": "up", "OB": "down",
        "OC": "right", "OD": "left", "[5~": "pgup", "[6~": "pgdn", "[H": "home", "[F": "end",
        "[1~": "home", "[4~": "end", "OH": "home", "OF": "end"}
MOUSE = re.compile(r"\[<(\d+);(\d+);(\d+)([Mm])")
CSI = re.compile(r"\[[0-9;?]*[ -/]*[@-~]")


def parse_keys(text):
    """Turns raw input into keys: characters, names such as 'up', and mouse tuples."""
    keys, i = [], 0
    while i < len(text):
        char = text[i]
        if char == "\x1b":
            rest = text[i + 1:]
            if not rest:
                keys.append("esc")
                i += 1
                continue
            match = MOUSE.match(rest)
            if match:
                button, x, y, kind = match.groups()
                keys.append(("mouse", int(button), int(y) - 1, int(x) - 1, kind == "M"))
                i += 1 + match.end()
                continue
            match = CSI.match(rest)
            if match:
                keys.append(KEYS.get(match.group(0), "?"))
                i += 1 + match.end()
                continue
            if rest[0] == "O" and len(rest) > 1:
                keys.append(KEYS.get(rest[:2], "?"))
                i += 3
                continue
            keys.append("?")   # Alt+key: ignored
            i += 2
            continue
        if char in "\r\n":
            keys.append("enter")
        elif char >= " " and char != "\x7f":
            keys.append(char)
        i += 1
    return keys


class Term:
    """Keys without echo, a hidden cursor and (optionally) the alternate screen
    and the mouse; all of it put back however the program ends."""

    def __init__(self, alt=True, mouse=False):
        self.alt, self.mouse = alt, mouse
        self.fd = sys.stdin.fileno() if sys.stdin.isatty() else None
        self.saved = None
        self.resized = True
        self.handlers = {}

    def _setup(self):
        if self.fd is not None:
            tty.setcbreak(self.fd)
        write(("\033[?1049h" if self.alt else "") + "\033[?25l"
              + ("\033[?1000h\033[?1006h" if self.mouse else ""))

    def _restore(self):
        write(("\033[?1000l\033[?1006l" if self.mouse else "") + "\033[0m"
              + ("\033[?1049l" if self.alt else "") + "\033[?25h")
        if self.fd is not None and self.saved:
            termios.tcsetattr(self.fd, termios.TCSADRAIN, self.saved)

    def _winch(self, *_):
        self.resized = True

    def _stop(self, *_):
        raise SystemExit(143)

    def _suspend(self, *_):
        # Ctrl+Z: give the terminal back, stop, and take it again on 'fg'.
        self._restore()
        signal.signal(signal.SIGTSTP, signal.SIG_DFL)
        os.kill(os.getpid(), signal.SIGTSTP)
        signal.signal(signal.SIGTSTP, self._suspend)
        self._setup()
        self.resized = True

    def __enter__(self):
        if self.fd is not None:
            self.saved = termios.tcgetattr(self.fd)
        for sig, handler in ((signal.SIGWINCH, self._winch), (signal.SIGTERM, self._stop),
                             (signal.SIGHUP, self._stop), (signal.SIGTSTP, self._suspend)):
            self.handlers[sig] = signal.signal(sig, handler)
        self._setup()
        return self

    def __exit__(self, *_):
        self._restore()
        for sig, handler in self.handlers.items():
            signal.signal(sig, handler)

    def keys(self, timeout):
        """Waits up to timeout seconds; returns the keys pressed meanwhile."""
        timeout = max(0.0, timeout)
        if self.fd is None:
            time.sleep(timeout)
            return []
        if not select.select([self.fd], [], [], timeout)[0]:
            return []
        data = os.read(self.fd, 4096)
        if data == b"\x1b" and select.select([self.fd], [], [], 0.03)[0]:
            data += os.read(self.fd, 4096)
        return parse_keys(data.decode("utf-8", "ignore"))

    def drain(self):
        while self.keys(0):
            pass


# --- the canvas --------------------------------------------------------------

TAIL = ""                 # right half of a double-width character
WIDE = frozenset("㉿")


def width(text):
    return len(text) + sum(char in WIDE for char in text)


class Canvas:
    def __init__(self, rows, cols):
        self.resize(rows, cols)

    def resize(self, rows, cols):
        self.h, self.w = rows, cols
        self.clear()
        self.front = [[None] * cols for _ in range(rows)]
        self.front_st = [[None] * cols for _ in range(rows)]

    def clear(self):
        style = look.text
        self.ch = [[" "] * self.w for _ in range(self.h)]
        self.st = [[style] * self.w for _ in range(self.h)]

    def put(self, r, c, text, style, limit=None):
        """Writes text from column c, clipped at limit; returns the column after it."""
        if not 0 <= r < self.h:
            return c + width(text)
        end = self.w if limit is None else min(limit, self.w)
        row, srow = self.ch[r], self.st[r]
        for char in text:
            size = 2 if char in WIDE else 1
            if c + size > end:
                break
            if c >= 0:
                if row[c] == TAIL and c > 0:
                    row[c - 1] = " "
                if row[c + size - 1] in WIDE and c + size < self.w:
                    row[c + size] = " "
                row[c], srow[c] = char, style
                if size == 2:
                    row[c + 1], srow[c + 1] = TAIL, style
            c += size
        return c

    def segs(self, r, c, segments, limit=None):
        for text, style in segments:
            c = self.put(r, c, text, style, limit)
        return c

    def fill(self, r, c, n, style, char=" "):
        if 0 <= r < self.h:
            for x in range(max(c, 0), min(c + n, self.w)):
                self.ch[r][x], self.st[r][x] = char, style

    def cell(self, r, c, char, style):
        if 0 <= r < self.h and 0 <= c < self.w:
            self.ch[r][c], self.st[r][c] = char, style

    def flush(self):
        """Sends the cells that changed since the last flush."""
        out, cur = [], None
        for r in range(self.h):
            row, srow, frow, fsrow = self.ch[r], self.st[r], self.front[r], self.front_st[r]
            if row == frow and srow == fsrow:
                continue
            w = self.w
            dirty = [row[c] != frow[c] or srow[c] != fsrow[c] for c in range(w)]
            for c in range(w):
                if dirty[c]:
                    if c and (row[c] == TAIL or frow[c] == TAIL):
                        dirty[c - 1] = True
                    if c + 1 < w and (row[c] in WIDE or frow[c] in WIDE):
                        dirty[c + 1] = True
            c = 0
            while c < w:
                if not dirty[c]:
                    c += 1
                    continue
                start = end = c
                gap, c = 0, c + 1
                while c < w and gap <= 4:
                    if dirty[c]:
                        end, gap = c, 0
                    else:
                        gap += 1
                    c += 1
                if row[start] == TAIL:
                    start -= 1
                out.append(f"\033[{r + 1};{start + 1}H")
                x = start
                while x <= end:
                    char = row[x]
                    if char == TAIL:
                        x += 1
                        continue
                    if srow[x] != cur:
                        cur = srow[x]
                        out.append(f"\033[0;{cur}m")
                    out.append(char)
                    x += 2 if char in WIDE else 1
                c = max(c, x)
            self.front[r], self.front_st[r] = row[:], srow[:]
        if out:
            write("".join(out))


# --- pieces ------------------------------------------------------------------

class Border:
    """$ signs round the screen with two bright comets running clockwise."""

    def __init__(self, rows, cols, step=3):
        cells = [(0, c) for c in range(cols)] + [(r, cols - 1) for r in range(1, rows)]
        cells += [(rows - 1, c) for c in range(cols - 2, -1, -1)] + [(r, 0) for r in range(rows - 2, 0, -1)]
        self.cells, self.step, self.pos = cells, step, TRAIL

    def tick(self):
        self.pos += self.step

    def draw(self, cv):
        n = len(self.cells)
        for r, c in self.cells:
            cv.ch[r][c], cv.st[r][c] = "$", look.dollar
        for head in (self.pos, self.pos + n // 2):
            for i, style in enumerate(look.trail):
                r, c = self.cells[(head - i) % n]
                cv.ch[r][c], cv.st[r][c] = "$", style


class Logo:
    """Block letters with a gradient, a drop shadow, a glint that
    sweeps across now and then, and a decrypt reveal when they first appear."""

    def __init__(self, rows):
        self.rows = rows
        self.w = max(len(row) for row in rows)
        self.reveal = [[random.uniform(0.05, 0.75) for _ in range(self.w)] for _ in rows]

    def draw(self, cv, top, left, t, shadow_bottom=None, glint=True):
        h = len(self.rows)
        last = top + h if shadow_bottom is None else shadow_bottom
        for r, line in enumerate(self.rows):
            if top + r + 1 > last:
                continue
            for c, char in enumerate(line):
                if char != " " and t >= self.reveal[r][c]:
                    cv.cell(top + r + 1, left + c + 1, "█" if char == "█" else char, look.shadow)
        sweep = (t % 5.0) * 45 - 12 if glint else -99
        for r, line in enumerate(self.rows):
            for c in range(self.w):
                char = line[c] if c < len(line) else " "
                if t < self.reveal[r][c]:
                    if t > 0:
                        cv.cell(top + r, left + c, random.choice(NOISE), random.choice(look.noise))
                    continue
                if char == " ":
                    continue
                distance = abs((c - r) - sweep)
                if distance < 1.5:
                    style = look.white_b
                elif distance < 3.5:
                    style = look.glint
                else:
                    style = look.logo[c * len(look.logo) // self.w]
                cv.cell(top + r, left + c, char, style)


class Life:
    """Conway's Game of Life on a small torus, seeded with a glider: the hacker
    emblem, alive. Two cells per character, using half blocks."""

    def __init__(self, size=10):
        self.n = size
        self.cells = {(0, 1), (1, 2), (2, 0), (2, 1), (2, 2)}
        self.dead = set()

    def step(self):
        n = self.n
        counts = Counter(((r + dr) % n, (c + dc) % n) for r, c in self.cells
                         for dr in (-1, 0, 1) for dc in (-1, 0, 1) if dr or dc)
        new = {cell for cell, k in counts.items() if k == 3 or (k == 2 and cell in self.cells)}
        self.dead, self.cells = self.cells - new, new

    def color(self, cell):
        return look.life[0 if cell in self.cells else 1 if cell in self.dead else 2]

    def draw(self, cv, top, left):
        for row in range(self.n // 2):
            for col in range(self.n):
                upper, lower = self.color((2 * row, col)), self.color((2 * row + 1, col))
                cv.cell(top + row, left + col, "▀", tc(upper, lower))


class Snake:
    """A snake that plays itself: shortest path to the $$, and when there is
    none, the move that leaves it the most room."""

    def __init__(self, w, h):
        self.w, self.h = max(w, 6), max(h, 2)
        self.max_len = max(4, min(26, self.w * self.h // 4))
        self.reset()

    def reset(self):
        y = self.h // 2
        self.body = deque((y, x) for x in (3, 2, 1))
        self.score, self.dying = 0, 0
        self.place_food()

    def place_food(self):
        taken = set(self.body)
        free = [(r, c) for r in range(self.h) for c in range(self.w) if (r, c) not in taken]
        self.food = random.choice(free) if free else None

    def around(self, cell):
        r, c = cell
        for nr, nc in ((r - 1, c), (r, c + 1), (r + 1, c), (r, c - 1)):
            if 0 <= nr < self.h and 0 <= nc < self.w:
                yield nr, nc

    def path(self, start, goal, blocked):
        previous, queue = {start: None}, deque([start])
        while queue:
            cell = queue.popleft()
            if cell == goal:
                steps = []
                while previous[cell] is not None:
                    steps.append(cell)
                    cell = previous[cell]
                return steps[::-1]
            for nxt in self.around(cell):
                if nxt not in previous and nxt not in blocked:
                    previous[nxt] = cell
                    queue.append(nxt)
        return None

    def room(self, start, blocked, enough=None):
        """Cells reachable from start; stops counting at enough."""
        seen, stack = {start}, [start]
        while stack and (enough is None or len(seen) < enough):
            for nxt in self.around(stack.pop()):
                if nxt not in seen and nxt not in blocked:
                    seen.add(nxt)
                    stack.append(nxt)
        return len(seen)

    def step(self):
        if self.dying:
            self.dying -= 1
            if not self.dying:
                self.reset()
            return
        head = self.body[0]
        blocked = set(self.body)
        blocked.discard(self.body[-1])      # the tail moves out of the way
        route = self.path(head, self.food, blocked) if self.food else None
        nxt = route[0] if route else None
        need = len(self.body) + 1
        if nxt is None or self.room(nxt, blocked | {head}, need) < need:
            options = [(self.room(cell, blocked | {head}, 4 * need), cell)
                       for cell in self.around(head) if cell not in blocked]
            nxt = max(options)[1] if options else None
        if nxt is None:
            self.dying = 14
            return
        self.body.appendleft(nxt)
        if nxt == self.food:
            self.score += 1
            if len(self.body) > self.max_len:
                self.body.pop()
            self.place_food()
        else:
            self.body.pop()

    def draw(self, cv, top, left, t):
        floor = "· " * self.w
        for r in range(self.h):
            cv.put(top + r, left, floor, look.dark)
        if self.food:
            r, c = self.food
            cv.put(top + r, left + 2 * c, "$$", look.gold_b if int(t * 4) % 2 else look.white_b)
        n = len(self.body)
        for i, (r, c) in enumerate(self.body):
            if self.dying:
                style = look.red_b if self.dying % 4 < 2 else look.dark
            else:
                style = look.snake[min(i * len(look.snake) // n, len(look.snake) - 1)]
            cv.put(top + r, left + 2 * c, "██", style)


class Game(Snake):
    """The same snake with a player at the keys. It grows with every $$ and
    speeds up; a wall or its own body ends the game."""

    TURNS = {"up": (-1, 0), "down": (1, 0), "left": (0, -1), "right": (0, 1),
             "w": (-1, 0), "s": (1, 0), "a": (0, -1), "d": (0, 1),
             "k": (-1, 0), "j": (1, 0), "h": (0, -1), "l": (0, 1)}

    def reset(self):
        super().reset()
        self.heading, self.turns = (0, 1), deque()
        self.state = "ready"             # then playing, paused, over or won

    @property
    def delay(self):
        """Seconds between steps."""
        return max(0.06, 0.15 - 0.004 * self.score)

    def steer(self, heading):
        """Queues a turn. Two may wait, so a quick up-left is not lost."""
        if self.state not in ("ready", "playing"):
            return
        last = self.turns[-1] if self.turns else self.heading
        if heading == (-last[0], -last[1]):
            return                       # it cannot turn back into itself
        self.state = "playing"
        if heading != last and len(self.turns) < 2:
            self.turns.append(heading)

    def pause(self):
        self.state = {"playing": "paused", "paused": "playing"}.get(self.state, self.state)

    def step(self):
        if self.state != "playing":
            return
        if self.turns:
            self.heading = self.turns.popleft()
        head = (self.body[0][0] + self.heading[0], self.body[0][1] + self.heading[1])
        tail = self.body.pop()           # it moves on before the head arrives
        if not (0 <= head[0] < self.h and 0 <= head[1] < self.w) or head in self.body:
            self.body.append(tail)
            self.state, self.dying = "over", 1
            return
        self.body.appendleft(head)
        if head == self.food:
            self.body.append(tail)
            self.score += 1
            self.place_food()
            if self.food is None:
                self.state = "won"


class Rain:
    """Matrix rain in an area of the canvas."""

    CHARS = "01ABCDEF$#@%&*+=<>?/"

    def __init__(self, top, left, h, w):
        self.top, self.left, self.h, self.w = top, left, h, w
        self.cols = list(range(0, w, 2))
        self.y = {c: random.randint(-h, h) for c in self.cols}
        self.speed = {c: random.choice((1, 1, 2)) for c in self.cols}
        self.born = [[-999] * w for _ in range(h)]
        self.char = [[" "] * w for _ in range(h)]
        self.frame = 0
        for _ in range(h):               # already falling when it is first seen
            self.step()

    def step(self):
        self.frame += 1
        for c in self.cols:
            if self.frame % self.speed[c]:
                continue
            y = self.y[c] + 1
            if 0 <= y < self.h:
                self.born[y][c] = self.frame
                self.char[y][c] = random.choice(self.CHARS)
            if y > self.h + len(look.rain):
                y = -random.randint(0, self.h // 2)
            self.y[c] = y
        for _ in range(self.w // 6):   # flicker inside the trails
            r, c = random.randrange(self.h), random.choice(self.cols)
            self.char[r][c] = random.choice(self.CHARS)

    def draw(self, cv):
        f = self.frame
        for r in range(self.h):
            born, chars, tr = self.born[r], self.char[r], self.top + r
            for c in self.cols:
                age = (f - born[c]) // self.speed[c]
                if age < len(look.rain):
                    cv.cell(tr, self.left + c, chars[c], look.rain[age])


def square_cells(w, h):
    cells = [(0, c) for c in range(w)] + [(r, w - 1) for r in range(1, h)]
    cells += [(h - 1, c) for c in range(w - 2, -1, -1)] + [(r, 0) for r in range(h - 2, 0, -1)]
    return cells


class Loader:
    """A square of $ signs with a bright trail running clockwise for three laps."""

    W, H, LAPS, TRAIL = 20, 10, 3, 10
    CELLS = square_cells(W, H)

    @classmethod
    def draw(cls, cv, top, left, fraction):
        done, n = fraction >= 1, len(cls.CELLS)
        for r in range(cls.H):
            cv.fill(top + r, left - 1, cls.W + 2, look.text)
        for r, c in cls.CELLS:
            cv.cell(top + r, left + c, "$", look.second_b if done else look.dollar)
        label, style = "COMPLETE", look.white_b
        if not done:
            at = int(fraction * cls.LAPS * n)
            for i in range(min(cls.TRAIL, at + 1)):
                r, c = cls.CELLS[(at - i) % n]
                cv.cell(top + r, left + c, "$", look.white_b if i == 0 else look.accent_b)
            label, style = f"LOADING {int(fraction * 100):3d}%", look.gold_b
        cv.put(top + (cls.H - 1) // 2, left + (cls.W - len(label)) // 2, label, style)


# --- preview -----------------------------------------------------------------

def preview_lines(theme, user, host, height):
    """Mock terminal lines in the theme's own colors: [(text, style)] each."""
    p, bg, fg = theme["palette"], theme["bg"], theme["fg"]

    def s(color, bold=False):
        return tc(color, bg, bold)

    plain, strong = s(fg), s(fg, True)
    top = [
        [(f"# {theme['about']}", s(p[8]))],
        [("┌──(", s(p[2])), (f"{user}㉿{host}", s(p[12], True)), (")-[", s(p[2])), ("~/ops", strong), ("]", s(p[2]))],
        [("└─", s(p[2])), ("$ ", s(p[12], True)), ("nmap -sV 10.10.14.7", plain)],
    ]
    middle = [
        [("PORT     STATE  SERVICE VERSION", strong)],
        [("22/tcp   ", plain), ("open   ", s(p[2])), ("ssh     ", s(p[6])), ("OpenSSH 9.6", plain)],
        [("80/tcp   ", plain), ("open   ", s(p[2])), ("http    ", s(p[6])), ("nginx 1.24", plain)],
        [("445/tcp  ", plain), ("closed ", s(p[1])), ("smb", s(p[6]))],
        [("└─", s(p[2])), ("$ ", s(p[12], True)), ("ls loot/", plain)],
        [("creds.txt  ", plain), ("exploit.py", s(p[10], True)), ("  ", plain),
         ("payloads/", s(p[12], True)), ("  notes.md", plain)],
        [("[+] ", s(p[2], True)), ("shell  ", plain), ("[!] ", s(p[3], True)), ("ids alert  ", plain),
         ("[-] ", s(p[1], True)), ("denied", plain)],
    ]
    palette = [[(" ", plain)] + [("███ ", s(p[i + offset])) for i in range(8)] for offset in (0, 8)]
    if height <= 2:
        return palette[:height]
    if height <= 5:
        return (top[1:] + palette)[-height:] if height < 4 else top[1:height - 1] + palette
    room = height - len(top) - len(palette)
    lines = top + middle[:room]
    spare = room - len(middle)
    for extra in preview_extras(s, p, plain) if spare > 0 else []:
        if len(extra) <= spare:              # tall windows: whole samples only
            lines += extra
            spare -= len(extra)
    return lines + palette


def preview_extras(s, p, plain):
    """More samples for tall windows, in the order they are added: code, a diff, a log."""
    def command(text):
        return [("└─", s(p[2])), ("$ ", s(p[12], True)), (text, plain)]

    key, name, string, note = s(p[5]), s(p[12]), s(p[3]), s(p[8])
    return [
        [[], command("cat probe.py"),
         [("def ", key), ("probe", name), ("(host, port=", plain), ("443", s(p[6])), ("):", plain),
          ("  # is it open?", note)],
         [("    with ", key), ("socket.", plain), ("create_connection", name), ("((host, port)) ", plain),
          ("as ", key), ("s:", plain)],
         [("        return ", key), ('f"open: {', string), ("s.getpeername()", plain), ('}"', string)]],
        [[], command("git diff"),
         [("@@ -1,2 +1,3 @@", s(p[6]))],
         [("-timeout = 30", s(p[1]))],
         [("+timeout = 2", s(p[2]))],
         [("+retries = 3", s(p[2]))]],
        [[], command("tail -2 auth.log"),
         [("12:04:31 ", note), ("INFO  ", s(p[2])), ("session opened for user root", plain)],
         [("12:04:34 ", note), ("WARN  ", s(p[3], True)), ("3 failed logins from 10.10.14.7", plain)]],
    ]


def contrast(a, b):
    """The WCAG contrast ratio of two colors, from 1 to 21."""
    def light(color):
        parts = [v / 255 for v in engine.rgb(color)]
        r, g, b = (v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4 for v in parts)
        return 0.2126 * r + 0.7152 * g + 0.0722 * b

    high, low = sorted((light(a), light(b)), reverse=True)
    return (high + 0.05) / (low + 0.05)


def os_name():
    try:
        with open("/etc/os-release", encoding="utf-8") as lines:
            for line in lines:
                if line.startswith("PRETTY_NAME="):
                    return line.split("=", 1)[1].strip().strip("\"'")
    except OSError:
        pass
    return platform.system() or "unknown"


def info_lines(name, theme, facts, height):
    """The panel beside the preview in wide windows: this machine and the theme."""
    p = theme["palette"]
    rows = facts + [("Theme", name + (" (yours)" if theme.get("user") else "")),
                    ("Contrast", f"{contrast(theme['fg'], theme['bg']):.1f}:1")]
    lines = [[(f"{label:<11}", look.second_n), (value, look.text)] for label, value in rows]
    lines += [[(f"{label:<11}", look.second_n), ("██ ", tc(theme[key], theme["bg"])), (theme[key], look.soft)]
              for label, key in (("Background", "bg"), ("Text", "fg"), ("Cursor", "cursor"))]
    if height >= len(lines) + 9:             # all 16 colors, or none of them
        lines.append([])
        for i in range(8):
            lines.append([part for n in (i, i + 8) for part in
                          ((f"{n:>2} ", look.dim), ("██ ", tc(p[n], theme["bg"])), (f"{p[n]}   ", look.soft))])
    return lines[:height]


PREVIEW_ROWS = 12         # the preview without extras
_preview_cache = {}


def draw_preview(cv, top, left, h, w, theme, user, host):
    base = tc(theme["fg"], theme["bg"])
    for r in range(h):
        cv.fill(top + r, left, w, base)
    key = (theme["bg"], theme["fg"], tuple(theme["palette"]), theme["about"], h)
    if key not in _preview_cache:
        _preview_cache[key] = preview_lines(theme, user, host, h)
    for i, line in enumerate(_preview_cache[key]):
        cv.segs(top + i, left + 1, line, left + w - 1)


# --- the install sequence ------------------------------------------------------
# A visual effect in the style of a package manager. Nothing is downloaded:
# the "packages" are the parts termi-theme really writes, and the real apply
# runs at the "Setting up" step, so its result is what is shown.

REPO = "termi://vault.termi-theme"
DEFAULT = None


def seg(text, fg=DEFAULT, bold=False):
    return (text, fg, bold)


def human(n):
    return f"{n:,} B" if n < 10000 else f"{n / 1000:.1f} kB"


def package_names(name):
    labels = engine.detected_terminals()
    return [f"termi-palette-{name}"] + (["termi-target-" + engine.slug(label) for label in labels]
                                        or ["termi-target-window"])


def package_size(package):
    return 900 + zlib.crc32(package.encode()) % 2600


def prompt_line(user, host):
    return [seg("┌──(", "accent"), seg(f"{user}㉿{host}", "second", True), seg(")-[", "accent"),
            seg("~", "white", True), seg("]", "accent")]


def type_command(user, host, command):
    yield ("line", prompt_line(user, host))
    base = [seg("└─", "accent"), seg("$ ", "second", True)]
    yield ("line", base)
    for i in range(1, len(command) + 1):
        yield ("replace", base + [seg(command[:i])])
        yield ("sleep", random.uniform(0.015, 0.05))
    yield ("sleep", 0.25)


def fetch(lines, number_from=1):
    """Get/Hit lines with apt's moving status line while each one downloads."""
    total = sum(size for _, _, size in lines)
    done = 0
    for i, (kind, what, size) in enumerate(lines, number_from):
        if kind == "Get":
            words = what.split()
            short = words[2] if len(words) > 3 and words[2].startswith("termi-") else words[-1]
            for part in (0.35, 0.8):
                pct = int((done + size * part) * 100 / max(total, 1))
                yield ("status", [seg(f"{pct}% [{i} {short} {human(int(size * part))}/{human(size)} "
                                      f"{int(part * 100)}%]")])
                yield ("sleep", random.uniform(0.02, 0.06))
            done += size
            yield ("line", [seg(f"Get:{i} {REPO} {what} [{human(size)}]")])
        else:
            yield ("line", [seg(f"Hit:{i} {REPO} {what}")])
            yield ("sleep", 0.05)
    yield ("status", None)
    return total


def reading_lists():
    yield ("line", [seg("Reading package lists... 0%")])
    yield ("sleep", 0.12)
    yield ("replace", [seg("Reading package lists... Done")])
    yield ("line", [seg("Building dependency tree... Done")])
    yield ("sleep", 0.05)
    yield ("line", [seg("Reading state information... Done")])
    yield ("sleep", 0.08)


def wrap_words(words, size=68, indent="  "):
    lines, line = [], indent
    for word in words:
        if len(line) + len(word) > size and line.strip():
            lines.append(line.rstrip())
            line = indent
        line += word + " "
    return lines + [line.rstrip()]


BAD = ("Could not", "No supported", "Some colors")


def result_lines(lines, code):
    for line in lines:
        bad = line.startswith(BAD)
        yield ("line", [seg(("✖ " if bad else "✔ ") + line, "red" if bad else "accent", True)])


def install_script(name, themes, first=True):
    user, host = whoami()
    theme = themes[name]
    yield from type_command(user, host, "termi-theme update")
    yield ("status", [seg("0% [Working]")])
    yield ("sleep", 0.3)
    index = [("Hit", "rolling InRelease", 0)]
    for other, data in themes.items():
        size = len(engine.scheme_text(other, data))
        index.append(("Get" if first else "Hit", f"rolling/{other} amd64 Palettes", size))
        index.append(("Get" if first else "Hit", f"rolling/{other} amd64 Contents (deb)", size // 3))
    index.append(("Get" if first else "Hit", "rolling/fx all Glyphs", len(json.dumps(ART))))
    start = time.monotonic()
    total = yield from fetch(index)
    took = max(time.monotonic() - start, 0.4)
    yield ("line", [seg(f"Fetched {human(total if first else 0)} in {max(1, round(took))}s "
                        f"({human(int((total if first else 0) / took))}/s)")])
    yield from reading_lists()
    yield ("line", [seg(f"{len(themes)} palettes available. Run 'termi-theme list' to see them.")])
    yield ("line", [])
    yield ("sleep", 0.3)

    yield from type_command(user, host, f"termi-theme install {name}")
    yield from reading_lists()
    packages = package_names(name)
    sizes = {package: package_size(package) for package in packages}
    total = sum(sizes.values())
    yield ("line", [seg("The following NEW packages will be installed:")])
    for line in wrap_words(packages):
        yield ("line", [seg(line, "accent")])
    yield ("line", [seg(f"0 upgraded, {len(packages)} newly installed, 0 to remove and 0 not upgraded.")])
    yield ("line", [seg(f"Need to get {human(total)} of archives.")])
    yield ("line", [seg(f"After this operation, {human(total * 3)} of additional disk space will be used.")])
    yield ("sleep", 0.3)
    yield from fetch([("Get", f"rolling/{name} amd64 {package} all {VERSION}", sizes[package])
                      for package in packages])
    yield ("line", [seg(f"Fetched {human(total)} in 0s ({human(total * 7)}/s)")])
    steps, done = 2 * len(packages) + 2, 0
    yield ("progress", 0.0)
    for i, package in enumerate(packages):
        yield ("line", [seg(f"Selecting previously unselected package {package}.")])
        if i == 0:
            yield ("line", [seg("(Reading database ... ")])
            for pct in range(5, 101, 5):
                yield ("replace", [seg(f"(Reading database ... {pct}%")])
                yield ("sleep", 0.012)
            files = 300 + zlib.crc32(name.encode()) % 900
            yield ("replace", [seg(f"(Reading database ... {files} files and directories currently installed.)")])
        yield ("line", [seg(f"Preparing to unpack .../{i}-{package}_{VERSION}_all.deb ...")])
        yield ("sleep", random.uniform(0.08, 0.2))
        yield ("line", [seg(f"Unpacking {package} ({VERSION}) ...")])
        done += 1
        yield ("progress", done / steps)
        yield ("sleep", random.uniform(0.08, 0.2))
    yield ("line", [seg(f"Setting up {packages[0]} ({VERSION}) ...")])
    result = yield ("call", lambda: engine.apply_theme(name, themes, window="caller"))
    lines, code = result if isinstance(result, tuple) else ([f"Could not apply the theme: {result}"], 1)
    done += 1
    yield ("progress", done / steps)
    failures = [line for line in lines if line.startswith("Could not")]
    for package in packages[1:]:
        yield ("sleep", random.uniform(0.08, 0.18))
        yield ("line", [seg(f"Setting up {package} ({VERSION}) ...")])
        done += 1
        yield ("progress", done / steps)
    for line in failures:
        yield ("line", [seg("E: ", "red", True), seg(line[0].lower() + line[1:])])
    yield ("line", [seg(f"Processing triggers for termi-theme ({VERSION}) ...")])
    yield ("progress", 1.0)
    yield ("sleep", 0.25)
    yield ("progress", None)
    if any("applied" in line for line in lines):
        yield ("osc", theme)
        yield ("line", [])
        yield ("granted",)
    yield ("line", [])
    yield from result_lines([line for line in lines if line not in failures], code)
    return lines, code


def reset_script():
    user, host = whoami()
    current = engine.current_theme()
    saved = {key for key in engine.load_backup() if key != "current"}
    labels = {key: label for key, label, *_ in engine.TARGETS}
    packages = ([f"termi-palette-{current}" if current else "termi-palette"]
                + [f"termi-target-{engine.slug(labels[key])}" for key in labels if key in saved])
    yield from type_command(user, host, "termi-theme purge")
    yield from reading_lists()
    if not saved:
        yield ("line", [seg("Package 'termi-palette' is not installed, so not removed")])
        yield ("line", [seg("0 upgraded, 0 newly installed, 0 to remove and 0 not upgraded.")])
    else:
        yield ("line", [seg("The following packages will be REMOVED:")])
        for line in wrap_words([package + "*" for package in packages]):
            yield ("line", [seg(line, "red")])
        yield ("line", [seg(f"0 upgraded, 0 newly installed, {len(packages)} to remove and 0 not upgraded.")])
        freed = sum(package_size(package) for package in packages) * 3
        yield ("line", [seg(f"After this operation, {human(freed)} disk space will be freed.")])
        yield ("line", [seg("(Reading database ... 100%")])
        yield ("sleep", 0.2)
        for package in packages:
            yield ("line", [seg(f"Removing {package} ({VERSION}) ...")])
            yield ("sleep", random.uniform(0.08, 0.18))
    result = yield ("call", lambda: engine.reset_all(window=False))
    lines, code = result if isinstance(result, tuple) else ([f"Could not reset: {result}"], 1)
    if saved:
        for package in packages:
            yield ("line", [seg(f"Purging configuration files for {package} ({VERSION}) ...")])
            yield ("sleep", 0.06)
        yield ("line", [seg(f"Processing triggers for termi-theme ({VERSION}) ...")])
    yield ("oscreset",)
    yield ("line", [])
    yield from result_lines(lines, code)
    return lines, code


class Console:
    """Plays a script inside the live menu, without stopping the animation."""

    def __init__(self, script):
        self.script, self.lines = script, []
        self.status = self.progress = None
        self.wait, self.fast, self.done = 0.0, False, False
        self.thread, self.box, self.result = None, [], ([], 0)

    def pump(self, now):
        while not self.done and now >= self.wait:
            value = None
            if self.thread:
                if self.thread.is_alive():
                    return
                self.thread, value = None, self.box.pop()
            try:
                item = self.script.send(value)
            except StopIteration as stop:
                self.done, self.result = True, stop.value or ([], 0)
                return
            kind = item[0]
            if kind == "sleep":
                self.wait = now + (0 if self.fast else item[1])
            elif kind == "line":
                self.lines.append(("text", item[1], now))
            elif kind == "replace":
                self.lines[-1] = ("text", item[1], now)
            elif kind == "status":
                self.status = item[1]
            elif kind == "progress":
                self.progress = item[1]
            elif kind == "granted":
                self.lines += [("art", 0, now), ("art", 1, now)]
            elif kind == "osc":
                engine.osc_apply(item[1])
            elif kind == "oscreset":
                engine.osc_reset()
            elif kind == "call":
                def run(job=item[1]):
                    try:
                        self.box.append(job())
                    except Exception as error:   # shown as the result
                        self.box.append(error)
                self.thread = threading.Thread(target=run, daemon=True)
                self.thread.start()


def live_style(role, bold):
    return look.soft if role is None and not bold else tc(look.role(role), look.bg, bold)


def plain_style(role, bold):
    if role is None:
        return "\033[0;1m" if bold else "\033[0m"
    return ink(look.role(role), bold)


def granted_row(row, age):
    """One row of ACCESS GRANTED as (shift, [(text, color)]): glitching for a
    moment, then a steady gradient."""
    art = ART["granted"][row]
    if age < 0.45:
        return random.choice((-2, -1, 0, 1, 2)), [(art, random.choice(look.glitch))]
    colors = look.logo_colors[::-1]
    return 0, [(char, colors[i * len(colors) // len(art)]) for i, char in enumerate(art)]


def draw_granted(cv, top, left, w, row, age):
    shift, segments = granted_row(row, age)
    x = left + max(0, (w - len(ART["granted"][0])) // 2) + shift
    cv.segs(top, x, [(text, tc(color, look.bg, True)) for text, color in segments], left + w)


def run_plain(script):
    """Plays a script on the normal screen, scrolling like the real thing, with
    the progress bar pinned to the last line."""
    rows, cols = term_size()
    value, code, region = None, 0, False
    status_shown = False

    def progress(fraction):
        label = f"Progress: [{int(fraction * 100):3d}%]"
        size = max(cols - len(label) - 4, 10)
        bar = "#" * int(size * fraction) + "." * (size - int(size * fraction))
        write(f"\0337\033[{rows};1H\033[0;30;42m{label}\033[0m [{bar}]\033[K\0338")

    with Term(alt=False) as term:
        fast = False
        try:
            while True:
                try:
                    item = script.send(value)
                except StopIteration as stop:
                    code = stop.value[1] if stop.value else 0
                    break
                value, kind = None, item[0]
                if kind in ("line", "replace", "granted") and status_shown:
                    write("\r\033[K")
                    status_shown = False
                if kind == "sleep":
                    if not fast and term.keys(item[1]):
                        fast = True
                elif kind == "line":
                    write("".join(plain_style(fg, bold) + text for text, fg, bold in item[1]) + "\033[0m\n")
                elif kind == "replace":
                    write("\033[1A\r\033[K" + "".join(plain_style(fg, bold) + text for text, fg, bold in item[1])
                          + "\033[0m\n")
                elif kind == "status":
                    if item[1]:
                        write("\r" + "".join(text for text, _, _ in item[1])[:cols - 1] + "\033[K")
                        status_shown = True
                elif kind == "progress":
                    if item[1] is None:
                        if region:
                            write(f"\0337\033[0;{rows}r\0338\0337\033[{rows};1H\033[0K\0338")
                            region = False
                    else:
                        if not region:
                            write(f"\n\0337\033[0;{rows - 1}r\0338\033[1A")
                            region = True
                        progress(item[1])
                elif kind == "granted":
                    for row in range(2):
                        write("".join(ink(color, True) + text for text, color in granted_row(row, 1.0)[1])
                              + "\033[0m\n")
                elif kind == "osc":
                    engine.osc_apply(item[1])
                elif kind == "oscreset":
                    engine.osc_reset()
                elif kind == "call":
                    try:
                        value = item[1]()
                    except Exception as error:   # shown as the result
                        value = error
        finally:
            if region:
                write(f"\0337\033[0;{rows}r\0338\0337\033[{rows};1H\033[0K\0338")
            if status_shown:
                write("\r\033[K")
    return code


# --- the boot screen --------------------------------------------------------------

class Boot:
    """Rain, the logo, the $ loader, the boot log and the signature as one scene
    in the theme's colors. As an intro it stops when the loader is done, and the
    install sequence takes over."""

    def __init__(self, quick=False, intro=None):
        self.k = 0.6 if intro else 0.4 if quick else 1.0
        self.intro = intro
        self.end = (3.0 if intro else 4.4) * self.k
        self.user, self.host = whoami()
        themes = engine.load_themes()
        current = engine.current_theme()
        self.current = current if current in themes else None
        self.palette = themes[intro or self.current or DEFAULT_THEME]["palette"]
        targets = engine.detected_terminals()
        mine = sum(1 for theme in themes.values() if theme.get("user"))
        self.log = [
            f"Started termi-theme palette engine v{VERSION}.",
            "Detected terminals: " + (", ".join(targets) if targets else "none (this window only)") + ".",
            f"Mounted theme vault: {len(themes)} themes, {mine} custom.",
            f"Selected palette: {intro}." if intro else f"Linked active palette: {self.current or 'none yet'}.",
            "Reached target Hacker Mode.",
        ]
        self.logos = {"logo": Logo(ART["logo"]), "mini": Logo(ART["mini"])}
        for logo in self.logos.values():
            logo.reveal = [[value * self.k for value in row] for row in logo.reveal]
        self.rain = None

    def signature(self):
        stamp = datetime.datetime.now().strftime("%a %d %b %Y %H:%M")
        return f"{self.user}@{self.host} · theme {self.current or 'none'} · {stamp}"

    def draw_log(self, cv, y, x, end, t):
        k = self.k
        for i, line in enumerate(self.log):
            at = (0.4 + 0.4 * i) * k
            if t < at:
                return
            mark = (" **** ", look.gold_b) if t < at + 0.2 * k else ("  OK  ", look.accent_b)
            cv.segs(y + i, x, [("[", look.text), mark, ("] ", look.text), (line, look.soft)], end)
        offset = int(t * 12)
        for i in range(8):
            color = self.palette[(i + offset) % 16]
            cv.put(y + 6 + i // 4, x + 9 * (i % 4), f"0x{color[1:].upper()} ", tc(color, look.bg), end)

    def draw(self, cv, top, left, h, w, t):
        k = self.k
        if not self.rain or (self.rain.h, self.rain.w) != (h, w):
            self.rain = Rain(top, left, h, w)
        self.rain.step()
        self.rain.draw(cv)
        big = w >= 64 and h >= 19
        gap = 1 if h >= 22 or not big else 0
        logo = self.logos["logo" if big else "mini"]
        rows = len(logo.rows) + 1
        y = top + max(0, (h - (rows + (Loader.H if big else 1) + 3 + 3 * gap)) // 2)
        x = left + (w - logo.w) // 2
        for r in range(rows):
            cv.fill(y + r, x - 1, logo.w + 3, look.text)
        logo.draw(cv, y, x, t, shadow_bottom=y + rows - 1, glint=t > 1.2 * k)
        y += rows + gap
        fraction = min(1.0, max(0.0, (t - 0.2 * k) / (2.4 * k)))
        if big:
            log_w = min(max(len(line) for line in self.log) + 9, w - Loader.W - 5)
            x = left + (w - Loader.W - 3 - log_w) // 2
            Loader.draw(cv, y, x, fraction)
            x += Loader.W + 3
            for r in range(Loader.H):
                cv.fill(y + r, x - 2, log_w + 3, look.text)
            self.draw_log(cv, y + 1, x, x + log_w, t)
            y += Loader.H + gap
        else:
            size = min(30, w - 16)
            filled = int(size * fraction)
            cv.segs(y, left + max(0, (w - size - 14) // 2),
                    [(" LOADING ", look.second_b), ("█" * filled, look.accent_b), ("░" * (size - filled), look.dark),
                     (f" {int(fraction * 100):3d}% ", look.gold_b)], left + w)
            y += 1 + gap
        if self.intro or t < 2.7 * k:
            return
        art_w = len(ART["granted"][0])
        for row in range(2):
            cv.fill(y + row, left + max(0, (w - art_w) // 2 - 1), art_w + 2, look.text)
            draw_granted(cv, y + row, left, w, row, t - 2.7 * k)
        if t >= 3.15 * k:
            text = f" {self.signature()} "
            cv.put(y + 2 + gap, left + max(0, (w - width(text)) // 2), text, look.soft, left + w)


def signature_line(boot):
    """The one line the splash leaves behind on the normal screen."""
    name, colors = "TERMI-THEME", look.logo_colors
    title = "".join(ink(colors[i * len(colors) // len(name)], True) + char for i, char in enumerate(name))
    return f"{ink(look.accent)}▌{title}{ink(look.accent)}▐ v{VERSION}\033[0m · {boot.signature()}"


def show_boot(boot):
    """Plays a boot screen on its own screen; any key skips it."""
    with Term() as term:
        cv = border = None
        start = time.monotonic()
        while True:
            if term.resized:
                term.resized = False
                rows, cols = term_size()
                cv, border = Canvas(rows, cols), Border(rows, cols)
            t = time.monotonic() - start
            cv.clear()
            border.tick()
            border.draw(cv)
            boot.draw(cv, 1, 1, rows - 2, cols - 2, t)
            cv.flush()
            if t > boot.end or term.keys(1 / 30):
                return


def boot_fits():
    rows, cols = term_size()
    return sys.stdout.isatty() and rows >= 12 and cols >= 56


def splash(quick=False):
    wear_current()
    boot = Boot(quick)
    if not sys.stdout.isatty():
        print(f"TERMI-THEME v{VERSION} · {boot.signature()}")
        return 0
    if boot_fits():
        show_boot(boot)
    print(signature_line(boot))
    return 0


# --- the snake game -----------------------------------------------------------------

def draw_box(cv, lines):
    """A small framed notice in the middle of the screen."""
    w = max(width(text) for text, _ in lines) + 6
    top, left = (cv.h - len(lines) - 2) // 2, (cv.w - w) // 2
    cv.put(top, left, "┌" + "─" * (w - 2) + "┐", look.accent_b)
    for i, (text, style) in enumerate(lines, 1):
        cv.put(top + i, left, "│" + " " * (w - 2) + "│", look.accent_b)
        cv.put(top + i, left + (w - width(text)) // 2, text, style)
    cv.put(top + len(lines) + 1, left, "└" + "─" * (w - 2) + "┘", look.accent_b)


def play(term):
    """The snake game on the whole screen, until the player quits."""
    best = engine.snake_best()
    game = cv = border = None
    record, term.resized = False, True   # sets up the screen on the first round
    frame, due, deadline = 1 / 30, 0.0, time.monotonic()
    start = deadline
    while True:
        if term.resized:
            term.resized = False
            rows, cols = term_size()
            cv, border = Canvas(rows, cols), Border(rows, cols, step=2)
            write("\033[0m\033[2J")
            size = max((cols - 6) // 2, 19), max(rows - 6, 6)
            if not game or game.state == "ready":
                game = Game(*size)
            elif game.state == "playing":
                game.pause()             # the board keeps its size until the next game
            fits = cols >= 2 * game.w + 6 and rows >= game.h + 6
        now = time.monotonic()
        if game.state == "playing" and now >= due:
            game.step()
            due = max(due + game.delay, now)
            if game.state in ("over", "won") and game.score > best:
                best, record = game.score, True
                engine.save_snake_best(best)
        cv.clear()
        border.tick()
        border.draw(cv)
        if fits:
            draw_game(cv, game, best, record, now - start)
        else:
            cv.put(rows // 2, 2, "enlarge the window, or press q", look.gold_b, cols - 2)
        cv.flush()
        deadline = max(deadline + frame, time.monotonic())
        while True:
            keys = term.keys(deadline - time.monotonic())
            for key in keys:
                key = key.lower() if isinstance(key, str) else None
                if key in ("q", "esc"):
                    if game.score > best:
                        engine.save_snake_best(game.score)
                    return
                if key in Game.TURNS and fits:
                    if game.state == "ready":
                        due = time.monotonic()
                    game.steer(Game.TURNS[key])
                elif game.state in ("over", "won"):
                    if key in ("enter", " "):
                        game, record = Game(*size), False
                        fits = cols >= 2 * game.w + 6 and rows >= game.h + 6
                elif key in ("p", " ") and fits:
                    game.pause()
                    due = time.monotonic() + game.delay
            if not keys or time.monotonic() >= deadline:
                break


def draw_game(cv, game, best, record, t):
    cv.segs(1, 3, [("SNAKE", look.accent_b), (f"  score {game.score}", look.gold_b),
                   (f"  best {max(best, game.score)}", look.soft),
                   ("  ·  arrows or WASD  ·  p pause  ·  q quit", look.dim)], cv.w - 2)
    left = (cv.w - 2 * game.w) // 2
    game.draw(cv, 3, left, t)
    edge = look.red_b if game.state == "over" else look.second_n
    for r in (2, 3 + game.h):
        cv.put(r, left - 1, "+" + "-" * (2 * game.w) + "+", edge)
    for r in range(game.h):
        cv.put(3 + r, left - 1, "|", edge)
        cv.put(3 + r, left + 2 * game.w, "|", edge)
    if game.state == "ready":
        draw_box(cv, [("Press an arrow key to start", look.white_b), ("Eat the $$, miss the walls", look.soft)])
    elif game.state == "paused":
        draw_box(cv, [("PAUSED", look.gold_b), ("p to go on", look.soft)])
    elif game.state in ("over", "won"):
        draw_box(cv, [("GAME OVER", look.red_b) if game.state == "over" else ("YOU FILLED THE BOARD", look.accent_b),
                      (f"score {game.score}" + ("  ·  new best!" if record else ""), look.gold_b),
                      ("Enter to play again, q to quit", look.soft)])


def snake():
    if not need_terminal("snake"):
        return 1
    wear_current()
    with Term() as term:
        play(term)
    return 0


# --- the live menu -------------------------------------------------------------

MIN_ROWS, MIN_COLS = 16, 60       # the compact menu; the full one starts at 24 by 80


def can_animate():
    return sys.stdin.isatty() and sys.stdout.isatty() and os.environ.get("TERM") != "dumb"


def live_ok():
    rows, cols = term_size()
    return can_animate() and rows >= MIN_ROWS and cols >= MIN_COLS


def short_name(name, width):
    """A theme name in exactly `width` columns. Long ones lose their middle, not
    their end, so my-long-theme-1 and my-long-theme-2 still look different."""
    if len(name) > width:
        tail = width // 3
        name = name[:width - 1 - tail] + "…" + name[-tail:]
    return name.ljust(width)


class LiveMenu:
    def __init__(self, term, fx):
        self.term, self.fx = term, fx and engine.load_settings().get("fx", True)
        self.themes = engine.load_themes()
        self.names = list(self.themes)
        self.current = engine.current_theme()
        self.sel = self.names.index(self.current) if self.current in self.names else 0
        self.scroll = 0
        self.user, self.host = whoami()
        self.targets = engine.detected_terminals()
        self.facts = [("System", os_name()), ("Shell", os.path.basename(os.environ.get("SHELL", "")) or "unknown")]
        self.logo, self.life = Logo(ART["logo"]), Life()
        self.msg = ("", "Pick a theme: ↑↓ and Enter, a number, or a click.", "second_n")
        self.log, self.hits = [], []
        self.mode, self.console, self.boot = "menu", None, None
        self.updated = False
        self.cv, self.frame, self.t0 = Canvas(1, 1), 0, time.monotonic()
        self.snake, self.best = None, engine.snake_best()
        self.worn = None

    # layout
    def layout(self):
        self.rows, self.cols = rows, cols = term_size()
        self.cv.resize(rows, cols)
        write("\033[0m\033[2J")
        self.small = rows < MIN_ROWS or cols < MIN_COLS
        self.compact = rows < 24 or cols < 80      # a one-line title instead of the logo
        if self.small:
            self.border = None
            return
        self.border = Border(rows, cols)
        self.x0, self.W = 2, cols - 4
        self.logo_top = 2 if rows >= 30 else 1
        shadow = 1 if rows >= 28 else 0
        self.tag_row = 1 if self.compact else self.logo_top + 5 + shadow
        self.status_row, self.msg_row, self.keys_row = rows - 2, rows - 3, rows - 4
        self.mid_top, self.mid_bot = self.tag_row + 1, self.keys_row - 1
        avail = self.mid_bot - self.mid_top + 1
        n = len(self.names)
        if self.compact:                 # the demo snake only gets rows nothing else needs
            spare = avail - 1 - max(n, PREVIEW_ROWS)
            self.A = min(8, spare) if spare >= 3 else 0
        else:
            self.A = min(8, max(3, avail - 1 - n))
        self.sep_row = self.mid_top + self.A
        self.L = avail - 1 - self.A
        cells = self.W // 2
        if self.A and (not self.snake or (self.snake.w, self.snake.h) != (cells, self.A)):
            self.snake = Snake(cells, self.A)
        self.arena_x = self.x0 + (self.W - 2 * cells) // 2
        self.swatches = self.W >= 70
        self.LW = 37 if self.W >= 100 else 30 if self.swatches else 20
        self.px = self.x0 + self.LW + 2
        rest = self.W - self.LW - 2
        self.PW, self.SW = min(rest, 76), 0
        if rest >= 93:                   # room for the system panel too
            self.PW = min(rest - 36, 76)
            self.SW = min(rest - self.PW - 2, 44)
        self.sx = self.px + self.PW + 2

    # drawing
    def draw(self, t):
        cv = self.cv
        if self.worn != self.sel:        # the menu wears the theme you look at
            self.worn = self.sel
            wear(self.themes[self.names[self.sel]])
        cv.clear()
        self.hits = []
        if self.small:
            for i, (text, style) in enumerate(((f"termi-theme needs {MIN_COLS}×{MIN_ROWS} or more", look.gold_b),
                                               (f"this window is {self.cols}×{self.rows}", look.text),
                                               ("enlarge it, or press q", look.second_n))):
                cv.put(self.rows // 2 - 1 + i, max(0, (self.cols - width(text)) // 2), text, style)
            return
        self.border.draw(cv)
        if self.mode == "boot":
            boot, start = self.boot
            boot.draw(cv, 1, 1, self.rows - 2, self.cols - 2, time.monotonic() - start)
            return
        (self.draw_title if self.compact else self.draw_header)(t)
        if self.mode == "menu":
            if self.A:
                self.draw_arena(t)
            self.draw_lists(t)
        elif self.mode == "install":
            self.draw_console(t)
        self.draw_footer(t)

    def draw_header(self, t):
        cv = self.cv
        left = self.x0 + max(0, (self.W - 75) // 2)
        self.logo.draw(cv, self.logo_top, left, t, shadow_bottom=self.tag_row - 1)
        self.life.draw(cv, self.logo_top, left + 65)
        parts = [("hacker-grade terminal themes", look.white_b), (" · ", look.dim), (f"v{VERSION}", look.gold_b),
                 (" · ", look.dim), (URL, look.second_n)]
        total = sum(width(text) for text, _ in parts)
        shown = int(max(0.0, t - 0.5) * 90)
        x = self.x0 + max(0, (self.W - total) // 2)
        left = shown
        for text, style in parts:
            if left <= 0:
                break
            x = cv.put(self.tag_row, x, text[:left], style)
            left -= len(text)
        if shown < total or int(t * 2) % 2 == 0:
            cv.put(self.tag_row, x, "█", look.accent_n)

    def draw_title(self, t):
        cv, name, end = self.cv, "TERMI-THEME", self.x0 + self.W
        sweep, x = int(t * 14) % 45, self.x0 + 1
        for i, char in enumerate(name):
            x = cv.put(self.tag_row, x, char, look.glint if i == sweep else look.logo[i * 6 // len(name)])
        x = cv.put(self.tag_row, x, f" v{VERSION}", look.gold_b)
        x = cv.segs(self.tag_row, x, [(" · ", look.dim), ("hacker-grade terminal themes", look.white_b)], end)
        if x + len(URL) + 3 <= end:
            cv.put(self.tag_row, end - len(URL) - 1, URL, look.second_n)

    def draw_arena(self, t):
        self.snake.draw(self.cv, self.mid_top, self.arena_x, t)
        for row in range(self.mid_top, self.mid_top + self.A):
            self.hits.append((row, self.x0, self.x0 + self.W, ("key", "n")))

    def draw_lists(self, t):
        cv = self.cv
        cv.fill(self.sep_row, self.x0, self.W, look.dark, "─")
        cv.put(self.sep_row, self.x0 + 1, " THEMES ", look.accent_b)
        theme = self.themes[self.names[self.sel]]
        label = f" PREVIEW · {self.names[self.sel]} "
        cv.put(self.sep_row, self.px, label, look.second_b)
        score = f" n: play snake · best {self.best} "
        used = self.px + len(label)
        if self.SW:
            used = cv.put(self.sep_row, self.sx, " SYSTEM ", look.second_b)
        if used + len(score) + 2 < self.x0 + self.W:
            cv.put(self.sep_row, self.x0 + self.W - len(score) - 1, score, look.dim)
        top, h = self.sep_row + 1, self.L
        if self.sel < self.scroll:
            self.scroll = self.sel
        elif self.sel >= self.scroll + h:
            self.scroll = self.sel - h + 1
        for i in range(h):
            idx = self.scroll + i
            if idx >= len(self.names):
                break
            name, row = self.names[idx], top + i
            data = self.themes[name]
            chosen = idx == self.sel
            bg = look.chosen_bg if chosen else look.bg
            cv.fill(row, self.x0, self.LW, tc(look.fg, bg))
            arrow_color = look.accent if int(t * 3) % 2 else look.white
            x = cv.put(row, self.x0, " ► " if chosen else "   ", tc(arrow_color, bg, True))
            x = cv.put(row, x, f"{NUMBERS[idx]} " if idx < len(NUMBERS) else "  ", tc(look.second, bg))
            x = cv.put(row, x, short_name(name, self.LW - (17 if self.swatches else 7)), tc(look.white if chosen else look.fg, bg, chosen))
            if self.swatches:
                x = cv.put(row, x, " ", tc(look.fg, bg))
                for color in [data["bg"], data["fg"], *data["palette"][1:7]]:
                    x = cv.put(row, x, "█", tc(color, bg))
                x += 1
            if name == self.current:
                cv.put(row, x, "●", tc(look.accent, bg, True))
            self.hits.append((row, self.x0, self.x0 + self.LW, ("theme", idx)))
        if self.scroll:
            cv.put(top, self.x0 + self.LW - 1, "▲", look.gold_b)
        if self.scroll + h < len(self.names):
            cv.put(top + h - 1, self.x0 + self.LW - 1, "▼", look.gold_b)
        draw_preview(cv, top, self.px, h, self.PW, theme, self.user, self.host)
        if self.SW:
            facts = self.facts + [("Window", f"{self.cols}×{self.rows}")]
            for i, line in enumerate(info_lines(self.names[self.sel], theme, facts, h)):
                cv.segs(top + i, self.sx + 1, line, self.sx + self.SW)
        for row in range(top, top + h):
            self.hits.append((row, self.px, self.px + self.PW, ("install", self.sel)))

    def draw_console(self, t):
        cv, con = self.cv, self.console
        top, bottom = self.mid_top, self.mid_bot
        chrome = tc(look.fg, look.chrome_bg)
        cv.fill(top, self.x0, self.W, chrome)
        for i, color in enumerate((look.red, look.second, look.accent)):
            cv.put(top, self.x0 + 1 + 2 * i, "●", tc(color, look.chrome_bg))
        title = f"{self.user}@{self.host}: ~"
        cv.put(top, self.x0 + (self.W - width(title)) // 2, title, chrome)
        room = bottom - top - 1
        lines = con.lines[-room:] if room > 0 else []
        for i, (kind, payload, born) in enumerate(lines):
            row = top + 1 + i
            if kind == "art":
                draw_granted(cv, row, self.x0, self.W, payload, t + self.t0 - born)
            else:
                cv.segs(row, self.x0 + 1, [(text, live_style(fg, bold)) for text, fg, bold in payload],
                        self.x0 + self.W)
        if con.progress is not None:
            label = f"Progress: [{int(con.progress * 100):3d}%]"
            size = self.W - len(label) - 4
            filled = int(size * con.progress)
            x = cv.put(bottom, self.x0 + 1, label, tc(look.bg, look.accent))
            cv.put(bottom, x, f" [{'#' * filled}{'.' * (size - filled)}]", look.soft)
        elif con.status:
            cv.segs(bottom, self.x0 + 1, [(text, live_style(fg, bold)) for text, fg, bold in con.status],
                    self.x0 + self.W)

    def draw_footer(self, t):
        cv = self.cv
        if self.mode == "menu":
            items = [("↑↓", "select"), ("⏎", "install"), ("x", "random"), ("n", "play snake"),
                     ("r", "reset"), ("q", "quit")]
            if self.W < 70:
                del items[0]             # the message line names the arrow keys
            x = self.x0
            for key, label in items:
                start = x
                x = cv.put(self.keys_row, x, key, look.gold_b)
                x = cv.put(self.keys_row, x + 1, label, look.text) + 2
                action = {"↑↓": None, "⏎": "enter"}.get(key, key)
                if action:
                    self.hits.append((self.keys_row, start, x - 2, ("key", action)))
        elif self.mode == "install":
            hint = "press any key to return" if self.console.done else "installing · any key to fast-forward"
            cv.put(self.keys_row, self.x0, hint, look.second_n)
        icon, text, style = self.msg
        cv.put(self.msg_row, self.x0, (icon + " " if icon else "") + text, getattr(look, style),
               self.x0 + self.W)
        spinner = "⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏"[int(t * 10) % 10]
        clock = datetime.datetime.now().strftime("%Y-%m-%d %H:%M:%S" if self.W >= 76 else "%H:%M:%S")
        right = self.x0 + self.W - len(clock)
        targets = ", ".join(self.targets) or "this window"
        cv.segs(self.status_row, self.x0, [
            (spinner + " ONLINE ", look.accent_b), (f"{self.user}@{self.host}", look.blue_b), ("  │  ", look.dark),
            ("active ", look.dim), (self.current or "none", look.magenta_b), ("  │  ", look.dark),
            (targets, look.dim)], right - 2)
        cv.put(self.status_row, right, clock, look.gold_n)

    # actions
    def say(self, lines, code):
        self.log += lines
        bad = [line for line in lines if line.startswith(BAD)]
        good = [line for line in lines if line not in bad]
        if code and bad:
            more = f" (+{len(bad) - 1} more)" if len(bad) > 1 else ""
            self.msg = ("✖", bad[0] + more, "red_b")
        elif good:
            self.msg = ("✔", good[0], "accent_b")

    def install(self, idx):
        name = self.names[idx]
        self.sel = idx
        if not self.fx:
            self.say(*engine.apply_theme(name, self.themes))
            self.current = engine.current_theme()
            return
        self.mode, self.boot = "boot", (Boot(intro=name), time.monotonic())
        self.console = Console(install_script(name, self.themes, first=not self.updated))
        self.updated = True

    def reset(self):
        if not self.fx:
            self.say(*engine.reset_all())
            self.current = engine.current_theme()
            return
        self.mode = "install"
        self.console = Console(reset_script())

    def finish_console(self):
        self.say(*self.console.result)
        self.current = engine.current_theme()
        self.mode, self.console = "menu", None

    def handle(self, key):
        """Returns False to quit."""
        mouse = isinstance(key, tuple)
        if mouse and not key[4]:
            return True              # button releases
        if self.small:
            return key not in ("q", "Q", "esc")
        if self.mode == "install":
            if self.console.done:
                self.finish_console()
            else:
                self.console.fast = True
            return True
        if self.mode == "boot":
            self.mode = "install"
            return True
        if mouse:
            _, button, row, col, _ = key
            if button in (64, 65):
                self.sel = (self.sel + (-1 if button == 64 else 1)) % len(self.names)
                return True
            for r, c0, c1, action in self.hits:
                if r == row and c0 <= col < c1:
                    kind, value = action
                    if kind == "theme":
                        if value == self.sel:
                            self.install(value)
                        else:
                            self.sel = value
                    elif kind == "install":
                        self.install(value)
                    else:
                        return self.handle(value)
                    break
            return True
        n = len(self.names)
        if key in ("up", "k", "left"):
            self.sel = (self.sel - 1) % n
        elif key in ("down", "j", "right", "\t"):
            self.sel = (self.sel + 1) % n
        elif key in ("pgup", "home"):
            self.sel = 0
        elif key in ("pgdn", "end"):
            self.sel = n - 1
        elif key in ("enter", " "):
            self.install(self.sel)
        elif len(key) == 1 and key in NUMBERS[:n]:
            self.install(NUMBERS.index(key))
        elif key in ("x", "X"):
            self.install(self.names.index(engine.pick_random(self.themes)))
        elif key in ("n", "N"):
            play(self.term)
            self.best = engine.snake_best()
            self.term.resized = True     # draw the menu afresh
        elif key in ("r", "R"):
            self.reset()
        elif key in ("q", "Q", "esc"):
            return False
        return True

    def tick(self, now):
        self.frame += 1
        if self.small:
            return
        self.border.tick()
        if self.frame % 4 == 0:
            self.life.step()
        if self.mode == "menu":
            if self.A and self.frame % 2 == 0:
                self.snake.step()
        elif self.mode == "install":
            self.console.pump(now)
        elif self.mode == "boot" and now - self.boot[1] > self.boot[0].end:
            self.mode = "install"

    def run(self):
        term, step = self.term, 1 / FPS
        deadline = time.monotonic()
        while True:
            if term.resized:
                term.resized = False
                self.layout()
            now = time.monotonic()
            self.tick(now)
            self.draw(now - self.t0)
            self.cv.flush()
            deadline = max(deadline + step, time.monotonic())
            while True:
                keys = term.keys(deadline - time.monotonic())
                for key in keys:
                    if not self.handle(key):
                        return
                if not keys or time.monotonic() >= deadline:
                    break


def menu(fx=True):
    if not live_ok():
        return plain_menu()
    app = None
    try:
        with Term(mouse=True) as term:
            app = LiveMenu(term, fx)
            app.run()
    finally:
        if app and app.log:
            print("\n".join(app.log))
    return 0


def banner():
    for row in ART["mini"]:
        if sys.stdout.isatty():
            print("".join(ink(look.logo_colors[i * 6 // len(row)], True) + char
                          for i, char in enumerate(row)) + "\033[0m")
        else:
            print(row)
    print(f"hacker-grade terminal themes · v{VERSION}\n")


def plain_menu():
    themes = engine.load_themes()
    names = list(themes)
    wear_current()
    banner()
    engine.cmd_list(themes)
    print()
    for key, name in zip(NUMBERS, names):
        print(f"  [{key}] {name}")
    print("  [x] random theme\n  [n] play snake\n  [r] reset to original\n  [q] quit\n")
    rows, cols = term_size()
    if can_animate() and not live_ok():
        print(f"This window is {cols}×{rows}; the live menu needs {MIN_COLS}×{MIN_ROWS} or more.\n")
    try:
        choice = input("termi-theme > ").strip()
    except EOFError:
        return 0
    if choice in ("q", ""):
        return 0
    if choice == "n":
        return snake()
    if choice == "r":
        return engine.say(*engine.reset_all())
    if choice == "x":
        return engine.say(*engine.apply_theme(engine.pick_random(themes), themes))
    if len(choice) == 1 and choice in NUMBERS[:len(names)]:
        return engine.say(*engine.apply_theme(names[NUMBERS.index(choice)], themes))
    print(f"Unknown choice: {choice}", file=sys.stderr)
    return 1


# --- commands that run on their own ---------------------------------------------

def need_terminal(what):
    if sys.stdin.isatty() and sys.stdout.isatty():
        return True
    print(f"{what} needs an interactive terminal", file=sys.stderr)
    return False


def preview(name, theme):
    user, host = whoami()
    rows, cols = term_size()
    w = min(max(cols, 40) - 2, 60) if sys.stdout.isatty() else 60
    wear(theme)
    print(f"{ink(look.accent, True)} PREVIEW · {name}\033[0m")
    cv = Canvas(12, w)
    draw_preview(cv, 0, 0, 12, w, theme, user, host)
    for r in range(cv.h):
        line, style = [], None
        for c in range(w):
            char = cv.ch[r][c]
            if char == TAIL:
                continue
            if cv.st[r][c] != style:
                style = cv.st[r][c]
                line.append(f"\033[0;{style}m")
            line.append(char)
        print(" " + "".join(line) + "\033[0m")
    print(f"\n Apply it with: termi-theme install {name}")
    return 0


def install(name, themes):
    rows, cols = term_size()
    if rows < 10 or cols < 60 or not sys.stdin.isatty():
        return engine.say(*engine.apply_theme(name, themes))
    wear(themes[name])
    if boot_fits():
        show_boot(Boot(intro=name))
    return run_plain(install_script(name, themes))
