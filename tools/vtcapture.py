#!/usr/bin/env python3
"""Runs a command in a pseudo-terminal, plays scripted key presses, and
records what the screen shows: as text, PNG screenshots or an animated SVG.

Used for the README demo and for testing the live menu without a person at
the keyboard. Example:

  tools/vtcapture.py --size 30x100 --keys '2.5:\\e[B;6:q' --snap 3 --png shot.png -- ./termi-theme

Keys and snapshot times are seconds from the start. Key strings take Python
escapes (\\r, \\e or \\x1b, \\t); '@resize=ROWSxCOLS' resizes the window.
"""
import argparse
import codecs
import fcntl
import html
import os
import pty
import re
import select
import struct
import sys
import termios
import time
import unicodedata

# xterm's default 16 colors; programs may change them with OSC 4.
BASE16 = ["#000000", "#cd0000", "#00cd00", "#cdcd00", "#0000ee", "#cd00cd", "#00cdcd", "#e5e5e5",
          "#7f7f7f", "#ff0000", "#00ff00", "#ffff00", "#5c5cff", "#ff00ff", "#00ffff", "#ffffff"]
CUBE = (0, 95, 135, 175, 215, 255)
BLOCKS = {"█": (0, 0, 1, 1), "▀": (0, 0, 1, 0.5), "▄": (0, 0.5, 1, 0.5), "▌": (0, 0, 0.5, 1),
          "▐": (0.5, 0, 0.5, 1), "▆": (0, 0.25, 1, 0.75), "▇": (0, 0.125, 1, 0.875)}


def color256(n, palette):
    if n < 16:
        return palette[n]
    if n < 232:
        n -= 16
        return "#%02x%02x%02x" % (CUBE[n // 36], CUBE[n // 6 % 6], CUBE[n % 6])
    v = 8 + 10 * (n - 232)
    return "#%02x%02x%02x" % (v, v, v)


class Screen:
    """Enough of a VT100/xterm to follow termi-theme, shells and apt-style output."""

    def __init__(self, rows, cols):
        self.R, self.C = rows, cols
        self.palette = list(BASE16)
        self.default_fg, self.default_bg = "#d0d0d0", "#0c0c0c"
        self.main, self.alt = self.blank_grid(), self.blank_grid()
        self.grid, self.in_alt = self.main, False
        self.y = self.x = 0
        self.top, self.bot = 0, rows - 1
        self.attr = (None, None, False)       # fg, bg, bold: None means default; ints are 256-color, strs '#rrggbb'
        self.saved = (0, 0, self.attr)
        self.main_saved = (0, 0)
        self.cursor = True
        self.pending = ""

    def resize(self, rows, cols):
        def fit(grid):
            grid = [row[:cols] + [[" ", (None, None, False)] for _ in range(cols - len(row))] for row in grid[:rows]]
            return grid + [[[" ", (None, None, False)] for _ in range(cols)] for _ in range(rows - len(grid))]
        self.R, self.C = rows, cols
        self.main, self.alt = fit(self.main), fit(self.alt)
        self.grid = self.alt if self.in_alt else self.main
        self.top, self.bot = 0, rows - 1
        self.y, self.x = min(self.y, rows - 1), min(self.x, cols - 1)

    def blank_row(self, attr=None):
        return [[" ", attr or (None, None, False)] for _ in range(self.C)]

    def blank_grid(self):
        return [self.blank_row() for _ in range(self.R)]

    def erase_attr(self):
        return (None, self.attr[1], False)

    def scroll_up(self):
        del self.grid[self.top]
        self.grid.insert(self.bot, self.blank_row(self.erase_attr()))

    def newline(self):
        if self.y == self.bot:
            self.scroll_up()
        elif self.y < self.R - 1:
            self.y += 1

    def put(self, char):
        wide = unicodedata.east_asian_width(char) in "WF"
        if self.x + wide >= self.C:
            if self.x >= self.C or wide:
                self.x = 0
                self.newline()
        if self.x >= self.C:
            self.x = 0
            self.newline()
        self.grid[self.y][self.x] = [char, self.attr]
        self.x += 1
        if wide and self.x < self.C:
            self.grid[self.y][self.x] = ["", self.attr]
            self.x += 1

    def sgr(self, params):
        fg, bg, bold = self.attr
        v = params or [0]
        i = 0
        while i < len(v):
            c = v[i]
            if c == 0:
                fg, bg, bold = None, None, False
            elif c == 1:
                bold = True
            elif c == 22:
                bold = False
            elif c in (38, 48) and i + 1 < len(v):
                if v[i + 1] == 5 and i + 2 < len(v):
                    value, i = v[i + 2], i + 2
                elif v[i + 1] == 2 and i + 4 < len(v):
                    value, i = "#%02x%02x%02x" % tuple(v[i + 2:i + 5]), i + 4
                else:
                    value = None
                if c == 38:
                    fg = value
                else:
                    bg = value
            elif c == 39:
                fg = None
            elif c == 49:
                bg = None
            elif 30 <= c <= 37:
                fg = c - 30
            elif 90 <= c <= 97:
                fg = c - 90 + 8
            elif 40 <= c <= 47:
                bg = c - 40
            elif 100 <= c <= 107:
                bg = c - 100 + 8
            i += 1
        self.attr = (fg, bg, bold)

    def osc(self, body):
        parts = body.split(";")
        try:
            code = int(parts[0])
        except ValueError:
            return
        if code == 4:
            for i in range(1, len(parts) - 1, 2):
                if re.fullmatch(r"#[0-9a-fA-F]{6}", parts[i + 1]):
                    self.palette[int(parts[i])] = parts[i + 1].lower()
        elif code == 10 and len(parts) > 1:
            self.default_fg = parts[1]
        elif code == 11 and len(parts) > 1:
            self.default_bg = parts[1]
        elif code == 104:
            self.palette = list(BASE16)
        elif code == 110:
            self.default_fg = "#d0d0d0"
        elif code == 111:
            self.default_bg = "#0c0c0c"

    def csi(self, private, params, final):
        nums = [int(p) if p else 0 for p in params.split(";")] if params else []
        n = (nums[0] or 1) if nums else 1
        if final == "A":
            self.y = max(self.top if self.y >= self.top else 0, self.y - n)
        elif final == "B":
            self.y = min(self.bot if self.y <= self.bot else self.R - 1, self.y + n)
        elif final == "C":
            self.x = min(self.C - 1, self.x + n)
        elif final == "D":
            self.x = max(0, min(self.x, self.C - 1) - n)
        elif final == "G":
            self.x = min(self.C - 1, n - 1)
        elif final in "Hf":
            self.y = min(self.R - 1, max(0, (nums[0] if nums else 1) - 1))
            self.x = min(self.C - 1, max(0, (nums[1] if len(nums) > 1 else 1) - 1))
        elif final == "X":
            for k in range(self.x, min(self.C, self.x + n)):
                self.grid[self.y][k] = [" ", self.erase_attr()]
        elif final == "K":
            mode = nums[0] if nums else 0
            span = range(self.x, self.C) if mode == 0 else range(0, self.x + 1) if mode == 1 else range(self.C)
            for k in span:
                if k < self.C:
                    self.grid[self.y][k] = [" ", self.erase_attr()]
        elif final == "J":
            mode = nums[0] if nums else 0
            if mode == 2 or mode == 3:
                for r in range(self.R):
                    self.grid[r] = self.blank_row(self.erase_attr())
            elif mode == 0:
                self.csi("", "0", "K")
                for r in range(self.y + 1, self.R):
                    self.grid[r] = self.blank_row(self.erase_attr())
        elif final == "m":
            self.sgr(nums)
        elif final == "r":
            self.top = max(0, (nums[0] or 1) - 1) if nums else 0
            self.bot = min(self.R - 1, ((nums[1] if len(nums) > 1 and nums[1] else self.R)) - 1)
            self.y = self.x = 0
        elif final in "hl" and private == "?":
            on = final == "h"
            for mode in nums:
                if mode == 25:
                    self.cursor = on
                elif mode == 1049 and on != self.in_alt:
                    self.in_alt = on
                    if on:
                        self.main_saved = (self.y, self.x)
                        self.alt = self.blank_grid()
                        self.grid = self.alt
                    else:
                        self.grid = self.main
                        self.y, self.x = self.main_saved

    def feed(self, text):
        data = self.pending + text
        self.pending = ""
        i, n = 0, len(data)
        while i < n:
            ch = data[i]
            if ch == "\x1b":
                if i + 1 >= n:
                    self.pending = data[i:]
                    return
                nxt = data[i + 1]
                if nxt == "[":
                    m = re.compile(r"\x1b\[([?<>=]?)([0-9;]*)([ -/]*)([@-~])").match(data, i)
                    if not m:
                        if len(data) - i < 64:       # a bold truecolor code is 42 long
                            self.pending = data[i:]
                            return
                        i += 2
                        continue
                    self.csi(m.group(1), m.group(2), m.group(4))
                    i = m.end()
                    continue
                if nxt == "]":
                    end = data.find("\x07", i)
                    st = data.find("\x1b\\", i)
                    ends = [e for e in (end, st) if e >= 0]
                    if not ends:
                        self.pending = data[i:]
                        return
                    stop = min(ends)
                    self.osc(data[i + 2:stop])
                    i = stop + (1 if stop == end else 2)
                    continue
                if nxt == "7":
                    self.saved = (self.y, self.x, self.attr)
                elif nxt == "8":
                    self.y, self.x, self.attr = self.saved
                i += 2
                continue
            if ch == "\r":
                self.x = 0
            elif ch == "\n":
                self.newline()
            elif ch == "\b":
                self.x = max(0, self.x - 1)
            elif ch >= " ":
                self.put(ch)
            i += 1

    # --- reading the screen back ---
    def text(self):
        lines = ["".join(cell[0] for cell in row).rstrip() for row in self.grid]
        while lines and not lines[-1]:
            lines.pop()
        return "\n".join(lines)

    def resolve(self, attr):
        fg, bg, bold = attr
        if isinstance(fg, int):
            fg = color256(fg + 8 if bold and fg < 8 else fg, self.palette)
        fg = fg or self.default_fg
        bg = color256(bg, self.palette) if isinstance(bg, int) else (bg or self.default_bg)
        return fg, bg, bold

    def snapshot(self):
        return {"cells": [[(cell[0],) + self.resolve(cell[1]) for cell in row] for row in self.grid],
                "bg": self.default_bg, "alt": self.in_alt}


def run(command, rows, cols, keys, snaps, every, duration, env=None):
    """Runs command; returns (snapshots, final screen, exit code)."""
    screen = Screen(rows, cols)
    pid, fd = pty.fork()
    if pid == 0:
        fcntl.ioctl(0, termios.TIOCSWINSZ, struct.pack("HHHH", rows, cols, 0, 0))
        os.environ.update(env or {})
        os.environ.setdefault("TERM", "xterm-256color")
        os.environ["COLORTERM"] = "truecolor"
        os.execvp(command[0], command)
    decoder = codecs.getincrementaldecoder("utf-8")("replace")
    start, shots = time.monotonic(), []
    keys, snaps = sorted(keys), sorted(snaps)
    next_frame = 0.0 if every else None
    while True:
        now = time.monotonic() - start
        while keys and keys[0][0] <= now:
            key = keys.pop(0)[1]
            if key.startswith("@resize="):          # e.g. @resize=24x80
                r, c = (int(v) for v in key[8:].split("x"))
                screen.resize(r, c)
                fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", r, c, 0, 0))
                os.kill(pid, 28)                     # SIGWINCH
            else:
                os.write(fd, key.encode())
        while snaps and snaps[0] <= now:
            shots.append((snaps.pop(0), screen.snapshot(), screen.text()))
        if next_frame is not None and next_frame <= now:
            shots.append((next_frame, screen.snapshot(), screen.text()))
            next_frame += every
        if now > duration:
            os.kill(pid, 15)
            break
        waits = [k[0] for k in keys[:1]] + snaps[:1] + ([next_frame] if next_frame is not None else [])
        timeout = max(0.002, min(waits + [now + 0.5]) - now)
        if not select.select([fd], [], [], timeout)[0]:
            continue
        try:
            data = os.read(fd, 65536)
        except OSError:
            break
        if not data:
            break
        screen.feed(decoder.decode(data))
    _, status = os.waitpid(pid, 0)
    return shots, screen, os.waitstatus_to_exitcode(status)


# --- pictures -----------------------------------------------------------------

def font_paths():
    regular = ["/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf"]
    bold = ["/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf"]
    fallback = ["/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
                "/usr/share/fonts/truetype/noto/NotoSansMono-Regular.ttf",
                "/usr/share/fonts/truetype/droid/DroidSansFallbackFull.ttf",
                "/usr/share/fonts/truetype/noto/NotoSansSymbols2-Regular.ttf"]
    return regular, bold, fallback


def has_glyph(font, char, cache={}):
    """True if the font draws char itself rather than its 'missing' box."""
    from PIL import Image, ImageDraw
    key = (id(font), char)
    if key not in cache:
        def look(c):
            img = Image.new("L", (40, 40))
            ImageDraw.Draw(img).text((4, 4), c, fill=255, font=font)
            return img.tobytes()
        cache[key] = look(char) != look("\U0010fffd")
    return cache[key]


def png(snapshot, path, cell_w=10, cell_h=20, pad=16):
    from PIL import Image, ImageDraw, ImageFont
    regular, bold, fallback = font_paths()
    fonts = [ImageFont.truetype(p, 16) for p in regular + bold]
    extra = []
    for p in fallback:
        try:
            extra.append(ImageFont.truetype(p, 16))
        except OSError:
            pass
    cells = snapshot["cells"]
    rows, cols = len(cells), len(cells[0])
    img = Image.new("RGB", (cols * cell_w + 2 * pad, rows * cell_h + 2 * pad), snapshot["bg"])
    draw = ImageDraw.Draw(img)
    for r, row in enumerate(cells):
        for c, (char, fg, bg, strong) in enumerate(row):
            x, y = pad + c * cell_w, pad + r * cell_h
            wide = 2 if c + 1 < cols and row[c + 1][0] == "" else 1
            draw.rectangle([x, y, x + cell_w * wide - 1, y + cell_h - 1], fill=bg)
            if char in BLOCKS:
                bx, by, bw, bh = BLOCKS[char]
                draw.rectangle([x + bx * cell_w, y + by * cell_h, x + (bx + bw) * cell_w - 1,
                                y + (by + bh) * cell_h - 1], fill=fg)
            elif char.strip():
                font = fonts[1 if strong else 0]
                if not has_glyph(font, char):
                    font = next((f for f in extra if has_glyph(f, char)), font)
                draw.text((x + (cell_w * wide) / 2, y + cell_h / 2), char, fill=fg, font=font, anchor="mm")
    img.save(path)


def svg_frame(snapshot, cell_w, cell_h, mask=None):
    """One screen as SVG elements: background runs, block glyphs as rectangles, text runs.
    With mask (a set of (row, column) cells) only those cells are drawn, each
    with an opaque background, to lay over an earlier frame."""
    out = []
    cells = snapshot["cells"]
    for r, row in enumerate(cells):
        y = r * cell_h
        drawn = [mask is None or (r, c) in mask for c in range(len(row))]
        if not any(drawn):
            continue
        c = 0
        while c < len(row):                       # background runs
            if not drawn[c]:
                c += 1
                continue
            bg = row[c][2]
            start = c
            while c < len(row) and drawn[c] and row[c][2] == bg:
                c += 1
            if bg != snapshot["bg"] or mask is not None:
                out.append(f'<rect x="{start * cell_w}" y="{y}" width="{(c - start) * cell_w}" '
                           f'height="{cell_h}" fill="{bg}"/>')
        c = 0
        while c < len(row):                       # block glyphs
            char, fg = row[c][0], row[c][1]
            if drawn[c] and char in BLOCKS:
                start = c
                while c < len(row) and drawn[c] and row[c][0] == char and row[c][1] == fg:
                    c += 1
                bx, by, bw, bh = BLOCKS[char]
                if char in "█▀▄▆▇":
                    out.append(f'<rect x="{start * cell_w}" y="{y + by * cell_h:g}" width="{(c - start) * cell_w}" '
                               f'height="{bh * cell_h:g}" fill="{fg}"/>')
                else:
                    for k in range(start, c):
                        out.append(f'<rect x="{k * cell_w + bx * cell_w:g}" y="{y}" width="{bw * cell_w:g}" '
                                   f'height="{cell_h}" fill="{fg}"/>')
                continue
            c += 1
        c = 0
        while c < len(row):                       # text runs
            char, fg, _, strong = row[c]
            if not drawn[c] or char in BLOCKS or not char.strip():
                c += 1
                continue
            start, text, size = c, [], 0
            while c < len(row) and drawn[c] and row[c][1] == fg and row[c][3] == strong \
                    and row[c][0] not in BLOCKS and (row[c][0].strip() or row[c][0] == ""):
                if row[c][0]:
                    text.append(row[c][0])
                c += 1
            size = c - start
            weight = ' font-weight="bold"' if strong else ""
            out.append(f'<text x="{start * cell_w}" y="{y + cell_h * 0.78:g}" textLength="{size * cell_w}" '
                       f'lengthAdjust="spacingAndGlyphs" fill="{fg}"{weight}>{html.escape("".join(text))}</text>')
    return "".join(out)


def changed_cells(old, new):
    """Cells that differ between two snapshots, with both halves of wide characters."""
    mask = set()
    for r, (a, b) in enumerate(zip(old["cells"], new["cells"])):
        for c, (x, y) in enumerate(zip(a, b)):
            if x != y:
                mask.add((r, c))
                if c + 1 < len(b) and b[c + 1][0] == "":
                    mask.add((r, c + 1))
                if c and y[0] == "":
                    mask.add((r, c - 1))
    return mask


def svg(frames, path, cell_w=9, cell_h=18, pad=14, title="termi-theme"):
    """An animated SVG that shows each frame for its time: plays in <img> tags on GitHub.
    A frame that differs a lot from the last full frame is drawn in full and
    stays up until the next full one; the others draw only the cells that
    changed, on top of it, during their own time."""
    cells = frames[0][1]["cells"]
    rows, cols = len(cells), len(cells[0])
    w, h = cols * cell_w + 2 * pad, rows * cell_h + 2 * pad + 28
    times = [t for t, _ in frames]
    total = times[-1] + max(times[-1] - times[-2], 1.0) if len(times) > 1 else 1.0
    parts = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}" '
             f'font-family="DejaVu Sans Mono, Menlo, Consolas, Liberation Mono, monospace" font-size="15">',
             f"<title>{html.escape(title)}</title>",
             "<style>.f{opacity:0;animation-duration:%.2fs;animation-iteration-count:infinite;"
             "animation-timing-function:steps(1,end)}</style>" % total,
             f'<rect width="{w}" height="{h}" rx="10" fill="#1c1c1c"/>',
             '<circle cx="20" cy="14" r="6" fill="#ff5f56"/><circle cx="40" cy="14" r="6" fill="#ffbd2e"/>'
             '<circle cx="60" cy="14" r="6" fill="#27c93f"/>',
             f'<text x="{w / 2}" y="19" fill="#9a9a9a" text-anchor="middle" font-size="13">'
             f"{html.escape(title)}</text>",
             f'<rect x="0" y="28" width="{w}" height="{h - 28}" fill="{frames[0][1]["bg"]}"/>']
    # Which frames are drawn in full.
    full, base = [], None
    for t, snapshot in frames:
        is_full = base is None or snapshot["bg"] != base["bg"] or \
            len(changed_cells(base, snapshot)) > rows * cols * 0.3
        full.append(is_full)
        if is_full:
            base = snapshot
    keyframes = []
    base = None
    for i, (t, snapshot) in enumerate(frames):
        if full[i]:
            later = [times[j] for j in range(i + 1, len(frames)) if full[j]]
            end = later[0] if later else total
            body = (f'<rect x="{-pad}" y="{-pad}" width="{w}" height="{h - 28}" fill="{snapshot["bg"]}"/>'
                    + svg_frame(snapshot, cell_w, cell_h))
            base = snapshot
        else:
            end = times[i + 1] if i + 1 < len(times) else total
            body = svg_frame(snapshot, cell_w, cell_h, changed_cells(base, snapshot))
        a, b = 100 * t / total, 100 * end / total
        keyframes.append(f"@keyframes k{i}{{0%{{opacity:0}}{a:.3f}%{{opacity:1}}{b:.3f}%{{opacity:0}}100%{{opacity:0}}}}"
                         if i else
                         f"@keyframes k{i}{{0%{{opacity:1}}{b:.3f}%{{opacity:0}}100%{{opacity:0}}}}")
        parts.append(f'<g class="f" style="animation-name:k{i}" transform="translate({pad},{28 + pad})">{body}</g>')
    parts.insert(3, "<style>" + "".join(keyframes) + "</style>")
    parts.append("</svg>")
    with open(path, "w", encoding="utf-8") as out:
        out.write("".join(parts))


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--size", default="30x100", help="ROWSxCOLS")
    parser.add_argument("--keys", default="", help="'t:keys;t:keys'")
    parser.add_argument("--snap", default="", help="times for snapshots, comma separated")
    parser.add_argument("--every", type=float, default=0, help="also snapshot every N seconds")
    parser.add_argument("--duration", type=float, default=30, help="stop after this many seconds")
    parser.add_argument("--png", help="PNG path for each snapshot; %%d becomes its number")
    parser.add_argument("--svg", help="animated SVG of all snapshots")
    parser.add_argument("--title", default="termi-theme")
    parser.add_argument("--text", action="store_true", help="print each snapshot as text")
    parser.add_argument("command", nargs="+")
    args = parser.parse_args()
    rows, cols = (int(v) for v in args.size.split("x"))
    keys = []
    for part in filter(None, re.split(r";(?=\d+(?:\.\d+)?:)", args.keys)):
        t, k = part.split(":", 1)
        keys.append((float(t), codecs.decode(k.replace("\\e", "\\x1b"), "unicode_escape")))
    snaps = [float(t) for t in args.snap.split(",") if t]
    shots, screen, code = run(args.command, rows, cols, keys, snaps, args.every, args.duration)
    shots.append((None, screen.snapshot(), screen.text()))
    for i, (t, snapshot, text) in enumerate(shots):
        label = f"{t:.1f}s" if t is not None else f"end (exit code {code})"
        if args.text:
            print(f"===== {label}  alt screen={snapshot['alt']}")
            print(text)
        if args.png and (t is not None or "%" in args.png):
            png(snapshot, args.png % i if "%" in args.png else args.png)
    if args.svg:
        svg([(t, snapshot) for t, snapshot, _ in shots if t is not None], args.svg, title=args.title)
    if not args.text:
        print(f"exit code {code}, {len([s for s in shots if s[0] is not None])} snapshots")


if __name__ == "__main__":
    main()
