import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
sys.path.insert(0, "C:/Users/ZachStermon/.claude/skills/pixel-art-studio/scripts")
from PIL import Image
from pixelstudio import Sprite, ramp
from kit import ASSETS, write_lua

HERE = Path(__file__).resolve().parent
INK = "#0e0f17"
SUIT = ramp("#2e2540", 4, 14, 0.45, 0.35)
GOLD = ramp("#e6b422", 4, 18, 0.45, 0.7)
CHARMS = ["lantern", "match", "mirror", "swap", "hex", "wax", "chalk", "coin"]


def house():
    s = Sprite(64, 56)
    s.polygon([(1, 55), (62, 55), (56, 41), (43, 37), (20, 37), (7, 41)], SUIT[1])
    s.polygon([(20, 37), (31, 52), (24, 55), (9, 55), (12, 42)], SUIT[2], only="opaque")
    s.polygon([(43, 37), (32, 52), (39, 55), (54, 55), (51, 42)], SUIT[2], only="opaque")
    s.polygon([(27, 38), (36, 38), (32, 50)], "#d8d0c0")
    s.polygon([(27, 39), (31, 41), (27, 43)], "#b13e53")
    s.polygon([(36, 39), (32, 41), (36, 43)], "#b13e53")
    s.rect(31, 40, 32, 42, "#e43b44")
    s.line(8, 41, 20, 37, SUIT[3]); s.line(43, 37, 55, 41, SUIT[3])
    s.ellipse(19, 15, 44, 39, "#1c1426")
    s.ellipse(21, 15, 40, 33, "#241a30", only="#1c1426")
    for ex in (25, 35):
        s.rect(ex - 1, 22, ex + 4, 27, "#6a2a1a", only="opaque")
        s.rect(ex, 23, ex + 3, 26, "#e86a28")
        s.rect(ex + 1, 23, ex + 2, 25, "#ffcd75")
        s.px(ex + 1, 24, "#fff6c8")
    for x in range(23, 41):
        t = (x - 31.5) / 9
        y = 31 + round(2.4 * (1 - t * t))
        s.line(x, 31 + round(0.6 * (1 - t * t)), x, y, "#e8e0c8")
        if x % 2 == 0:
            s.px(x, y, "#9a8f78")
    s.line(23, 30, 40, 30, "#3a1020")
    s.rect(22, 0, 41, 15, "#1a1424")
    s.rect(22, 0, 25, 15, "#2e2540")
    s.line(22, 0, 41, 0, "#4a3d62")
    s.rect(22, 11, 41, 13, "#7a2030")
    s.line(22, 11, 41, 11, "#b13e53")
    s.ellipse(13, 14, 50, 19, "#120e1a")
    s.line(15, 15, 30, 15, "#3a2f4d")
    s.outline(INK, where="outside")
    return s.composite(1)


def candle(wax):
    w = ramp(wax, 4, 12, 0.5, 0.4)
    s = Sprite(9, 16)
    s.rect(1, 3, 7, 15, w[1])
    s.rect(1, 3, 3, 15, w[2])
    s.px(2, 4, w[3])
    s.line(1, 3, 7, 3, w[3])
    s.px(6, 4, w[2]); s.px(6, 5, w[2]); s.px(2, 6, w[3])
    s.rect(1, 14, 7, 15, w[0])
    s.line(4, 0, 4, 2, "#3a2a1a")
    s.outline(INK, where="outside")
    im = s.composite(1)
    return im


def flame(k):
    s = Sprite(7, 9)
    if k == 0:
        s.ellipse(1, 2, 5, 8, "#e86a28"); s.ellipse(2, 4, 4, 8, "#ffcd75"); s.px(3, 1, "#e86a28"); s.px(3, 6, "#fff6c8")
    else:
        s.ellipse(1, 3, 5, 8, "#e86a28"); s.ellipse(2, 5, 4, 8, "#ffcd75"); s.px(2, 1, "#e86a28"); s.px(2, 2, "#e86a28"); s.px(3, 6, "#fff6c8")
    return s.composite(1)


def keg():
    wood = ramp("#8a5a3b", 4, 12, 0.5, 0.45)
    s = Sprite(24, 26)
    s.ellipse(2, 3, 21, 25, wood[1])
    s.rect(4, 3, 19, 25, wood[1])
    s.ellipse(2, 3, 13, 25, wood[2], only="opaque")
    for x in (7, 11, 15):
        s.line(x, 4, x, 24, wood[0], only="opaque")
    for y in (6, 21):
        s.line(2, y, 21, y, "#566c86", only="opaque")
        s.line(2, y + 1, 21, y + 1, "#333c57", only="opaque")
    s.ellipse(4, 1, 19, 5, wood[0])
    s.ellipse(5, 2, 18, 4, wood[3])
    bone = "#e8e0c8"
    s.line(6, 9, 17, 20, bone); s.line(17, 9, 6, 20, bone)
    s.px(5, 9, bone); s.px(6, 8, bone); s.px(18, 9, bone); s.px(17, 8, bone)
    s.px(5, 20, bone); s.px(6, 21, bone); s.px(18, 20, bone); s.px(17, 21, bone)
    s.ellipse(8, 8, 15, 15, bone)
    s.rect(9, 14, 14, 17, bone)
    s.rect(9, 11, 10, 12, INK); s.rect(13, 11, 14, 12, INK)
    s.px(11, 14, "#5a3a28"); s.px(12, 14, "#5a3a28")
    s.px(10, 17, "#9a8f78"); s.px(12, 17, "#9a8f78")
    s.outline(INK, where="outside")
    return s.composite(1)


def icon(name):
    s = Sprite(16, 16)
    if name == "lantern":
        s.rect(5, 1, 10, 2, "#566c86"); s.line(7, 0, 8, 0, "#94b0c2")
        s.rect(4, 3, 11, 12, "#333c57"); s.rect(5, 4, 10, 11, "#ffcd75"); s.rect(6, 5, 9, 10, "#fff6c8")
        s.rect(7, 7, 8, 9, "#e86a28"); s.rect(4, 13, 11, 14, "#566c86")
    elif name == "match":
        s.line(3, 13, 10, 6, "#c99a72"); s.line(4, 13, 11, 6, "#8a5a3b")
        s.circle(11, 5, 2, "#b13e53", fill=True)
        s.ellipse(10, 0, 14, 4, "#e86a28"); s.px(12, 2, "#ffcd75")
    elif name == "mirror":
        s.line(4, 11, 2, 14, "#8a5a3b"); s.line(5, 12, 3, 15, "#5a3a28")
        s.circle(9, 6, 5, GOLD[1], fill=True); s.circle(9, 6, 4, "#73eff7", fill=True)
        s.circle(8, 5, 2, "#c8f8fc", fill=True)
        s.line(7, 3, 10, 7, "#333c57"); s.line(10, 7, 9, 10, "#333c57")
    elif name == "swap":
        s.rect(1, 2, 7, 11, "#f6e7c1"); s.rect(8, 5, 14, 14, "#f6e7c1")
        s.rect(1, 2, 7, 11, "#5a3a28", fill=False); s.rect(8, 5, 14, 14, "#5a3a28", fill=False)
        s.line(5, 13, 9, 13, "#e43b44"); s.px(8, 12, "#e43b44")
        s.line(6, 1, 10, 1, "#41a6f6"); s.px(7, 2, "#41a6f6")
    elif name == "hex":
        s.circle(7, 7, 6, "#5d275d", fill=True)
        s.circle(7, 7, 6, "#8f4aa8")
        s.ellipse(3, 5, 11, 9, "#f4f4f4"); s.circle(7, 7, 1, "#e43b44", fill=True); s.px(7, 7, INK)
        s.line(7, 13, 7, 15, "#8f4aa8")
    elif name == "wax":
        s.rect(5, 6, 10, 15, "#f0e6c8"); s.rect(5, 6, 6, 15, "#fffaf0"); s.line(7, 3, 7, 5, "#3a2a1a")
        s.ellipse(6, 0, 9, 4, "#ffcd75")
        s.line(12, 2, 12, 6, "#a7f070"); s.line(10, 4, 14, 4, "#a7f070")
    elif name == "chalk":
        s.line(2, 13, 11, 4, "#f4f4f4"); s.line(3, 13, 12, 4, "#c8d0dc"); s.line(3, 14, 12, 5, "#94b0c2")
        s.line(9, 12, 13, 12, "#f4f4f4"); s.line(11, 10, 11, 14, "#f4f4f4")
    elif name == "coin":
        s.circle(7, 7, 6, GOLD[1], fill=True); s.circle(7, 7, 6, GOLD[0])
        s.circle(7, 7, 4, GOLD[2])
        s.rect(4, 2, 7, 12, GOLD[3], only=GOLD[2])
        s.px(5, 6, INK); s.px(9, 6, INK); s.line(5, 9, 9, 9, INK)
        s.px(9, 9, "#e43b44")
    else:
        raise ValueError(name)
    s.outline(INK, where="outside")
    return s.composite(1)


def main():
    parts = {}
    sheet = Image.new("RGBA", (16 * len(CHARMS), 16 + 56), (0, 0, 0, 0))
    for i, n in enumerate(CHARMS):
        sheet.paste(icon(n), (i * 16, 0))
    sheet.paste(house(), (0, 16)); parts["house"] = (0, 16, 64, 56)
    sheet.paste(candle("#f0e6c8"), (64, 16)); parts["candle"] = (64, 16, 9, 16)
    sheet.paste(candle("#3a2f4d"), (73, 16)); parts["blackCandle"] = (73, 16, 9, 16)
    sheet.paste(flame(0), (82, 16)); parts["flame1"] = (82, 16, 7, 9)
    sheet.paste(flame(1), (89, 16)); parts["flame2"] = (89, 16, 7, 9)
    sheet.paste(keg(), (96, 16)); parts["keg"] = (96, 16, 24, 26)
    ASSETS.mkdir(parents=True, exist_ok=True)
    sheet.save(ASSETS / "lasthand.png")
    lines = ["-- Generated by pixel-art/lasthand/build.py", "return {",
             "  charms = { " + ", ".join(f'"{n}"' for n in CHARMS) + " },", "  icon = 16,"]
    for k, (x, y, w, h) in parts.items():
        lines.append(f"  {k} = {{ x = {x}, y = {y}, w = {w}, h = {h} }},")
    lines += ["}", ""]
    write_lua(ASSETS / "lasthand.lua", "\n".join(lines))
    bg = Image.new("RGBA", sheet.size, (60, 40, 50, 255))
    bg.alpha_composite(sheet)
    bg.resize((sheet.width * 6, sheet.height * 6), Image.NEAREST).save(HERE / "preview.png")


main()
