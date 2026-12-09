from pathlib import Path
from PIL import Image

# Button pictures for Gridiron Dynasty's hints, the diamonds over the receivers, the move pad and the help pages.
# Every picture is set out here pixel by pixel at the size it is drawn at.
# Run: python pixel-art/gridiron/buttons.py   (writes assets/gridiron_buttons.png and .lua, and a preview here)
HERE = Path(__file__).resolve().parent
ASSETS = HERE.parents[1] / "holeshotgames" / "app" / "assets"

INK = (14, 15, 23, 255)
WHITE = (244, 244, 244, 255)
SHADE = (14, 15, 23, 120)


def rgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4)) + (255,)


def mix(c, d, k):
    return tuple(int(round(c[i] + (d[i] - c[i]) * k)) for i in range(3)) + (255,)


FACE = {"a": rgb("#e43b44"), "b": rgb("#e6b422"), "x": rgb("#8f4aa8"), "y": rgb("#38b764")}
SLATE, STEEL, SILVER = rgb("#566c86"), rgb("#333c57"), rgb("#94b0c2")

GLYPH = {
    "A": [".#.", "#.#", "###", "#.#", "#.#"],
    "B": ["##.", "#.#", "##.", "#.#", "##."],
    "X": ["#.#", "#.#", ".#.", "#.#", "#.#"],
    "Y": ["#.#", "#.#", ".#.", ".#.", ".#."],
    "L": ["#..", "#..", "#..", "#..", "###"],
    "R": ["##.", "#.#", "##.", "#.#", "#.#"],
    "2": ["##.", "..#", ".#.", "#..", "###"],
}

DISC = [
    "..#####..",
    ".#######.",
    "#########",
    "#########",
    "#########",
    "#########",
    "#########",
    ".#######.",
    "..#####..",
]
RING = [".###.", "#...#", "#...#", "#...#", ".###."]
HALO = [
    "...#####...",
    "..#.....#..",
    ".#.......#.",
    "#.........#",
    "#.........#",
    "#.........#",
    "#.........#",
    "#.........#",
    ".#.......#.",
    "..#.....#..",
    "...#####...",
]
CROSS = [
    "...#####...",
    "...#ooo#...",
    "...#ooo#...",
    "####ooo####",
    "#ooooooooo#",
    "#ooooooooo#",
    "#ooooooooo#",
    "####ooo####",
    "...#ooo#...",
    "...#ooo#...",
    "...#####...",
]


def blank(w, h):
    return Image.new("RGBA", (w, h), (0, 0, 0, 0))


def put(im, x, y, c):
    if 0 <= x < im.width and 0 <= y < im.height:
        im.putpixel((x, y), c)


def glyph(im, ch, x, y, c):
    for j, row in enumerate(GLYPH[ch]):
        for i, v in enumerate(row):
            if v == "#":
                put(im, x + i, y + j, c)


def inside(mask, x, y):
    return 0 <= y < len(mask) and 0 <= x < len(mask[0]) and mask[y][x] == "#"


def disc(name):
    """A face button: its colour, a key line, light from the top left and its letter."""
    c = FACE[name]
    im = blank(9, 9)
    for y in range(9):
        for x in range(9):
            if not inside(DISC, x, y):
                continue
            edge = not all(inside(DISC, x + dx, y + dy) for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)))
            if edge:
                put(im, x, y, INK)
            elif y == 1 or (x == 1 and y < 5):
                put(im, x, y, mix(c, WHITE, 0.35))
            elif y == 7 or (x == 7 and y > 3):
                put(im, x, y, mix(c, INK, 0.3))
            else:
                put(im, x, y, c)
    glyph(im, name.upper(), 3, 2, INK if name == "b" else WHITE)
    return im


def ring():
    """One of the other three buttons in a diamond: a thin circle with a shadow under it."""
    im = blank(6, 6)
    for y, row in enumerate(RING):
        for x, v in enumerate(row):
            if v == "#":
                put(im, x + 1, y + 1, SHADE)
    for y, row in enumerate(RING):
        for x, v in enumerate(row):
            if v == "#":
                put(im, x, y, WHITE)
    return im


def halo():
    im = blank(11, 11)
    for y, row in enumerate(HALO):
        for x, v in enumerate(row):
            if v == "#":
                put(im, x, y, WHITE)
    return im


def pill(text):
    """A shoulder button or trigger: a rounded bar with its name."""
    w = 5 + 4 * len(text)
    im = blank(w, 9)
    for y in range(9):
        for x in range(w):
            corner = (x in (0, w - 1)) and (y in (0, 8))
            if corner:
                continue
            edge = x in (0, w - 1) or y in (0, 8) or ((x in (1, w - 2)) and (y in (1, 7)))
            if edge:
                put(im, x, y, INK)
            elif y == 1:
                put(im, x, y, mix(SLATE, WHITE, 0.4))
            elif y == 7:
                put(im, x, y, STEEL)
            else:
                put(im, x, y, SLATE)
    for i, ch in enumerate(text):
        glyph(im, ch, 3 + i * 4, 2, WHITE)
    return im


def cross(lit):
    """The D-pad. lit is "", "h" or "v": the arms to light."""
    im = blank(11, 11)
    for y, row in enumerate(CROSS):
        for x, v in enumerate(row):
            if v == "#":
                put(im, x, y, INK)
            elif v == "o":
                arm_h, arm_v = x < 4 or x > 6, y < 4 or y > 6
                c = SILVER
                if (lit == "h" and arm_h) or (lit == "v" and arm_v):
                    c = rgb("#ffcd75")
                elif lit and (arm_h or arm_v):
                    c = SLATE
                elif (x, y) == (5, 5):
                    c = SLATE
                put(im, x, y, c)
    return im


def stick():
    im = blank(9, 9)
    for y in range(9):
        for x in range(9):
            if not inside(DISC, x, y):
                continue
            edge = not all(inside(DISC, x + dx, y + dy) for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)))
            put(im, x, y, INK if edge else STEEL)
    for y in range(3, 6):
        for x in range(3, 6):
            put(im, x, y, SILVER)
    put(im, 3, 3, WHITE)
    return im


def main():
    parts = [(n, disc(n)) for n in "abxy"]
    parts += [("ring", ring()), ("halo", halo())]
    parts += [(t.lower(), pill(t)) for t in ("L", "R", "L2", "R2")]
    parts += [("dpad", cross("")), ("dpad_h", cross("h")), ("dpad_v", cross("v")), ("stick", stick())]
    w = sum(im.width + 1 for _, im in parts)
    sheet = blank(w, 11)
    meta, x = [], 0
    for name, im in parts:
        sheet.alpha_composite(im, (x, 0))
        meta.append(f"{name} = {{ {x}, 0, {im.width}, {im.height} }}")
        x += im.width + 1
    ASSETS.mkdir(parents=True, exist_ok=True)
    sheet.save(ASSETS / "gridiron_buttons.png")
    (ASSETS / "gridiron_buttons.lua").write_text(
        "-- Generated by pixel-art/gridiron/buttons.py\nreturn { " + ", ".join(meta) + " }\n", encoding="utf-8", newline="\n")

    k = 10
    prev = Image.new("RGBA", (w * k + 16, 11 * k + 16), (56, 120, 70, 255))
    prev.alpha_composite(sheet.resize((w * k, 11 * k), Image.NEAREST), (8, 8))
    prev.save(HERE / "buttons_preview.png")


main()
