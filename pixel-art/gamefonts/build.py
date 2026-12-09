from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw, ImageFont

# Display lettering for the two large games, baked into image fonts for LÖVE (lib/font.lua loads them).
# Each face starts from a stock Windows font rendered without smoothing, then gets its own pixel treatment:
#   gridiron: slanted block capitals with a two-tone fill, a dark keyline and a drop shadow, like a team wordmark
#   crown:    roman capitals with small capitals for lower case, lit from the top left as if cut in stone
# Glyphs are drawn in white and greys so the game can tint them; the keyline and shadow stay dark.
# Run on Windows: python pixel-art/gamefonts/build.py
HERE = Path(__file__).resolve().parent
ASSETS = HERE.parents[1] / "holeshotgames" / "app" / "assets"
FONTS = Path("C:/Windows/Fonts")
SEP = (255, 0, 255, 255)
UPPER = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
LOWER = UPPER.lower()
MARKS = " 0123456789.,:;!?'\"-+/()%&*#$"


def mask(font, ch):
    """The glyph as a boolean array on a shared baseline, without smoothing."""
    asc, desc = font.getmetrics()
    w = max(1, int(np.ceil(font.getlength(ch))))
    im = Image.new("1", (w + 4, asc + desc), 0)
    d = ImageDraw.Draw(im)
    d.fontmode = "1"
    d.text((2, 0), ch, font=font, fill=1)
    return np.array(im, bool)


def shift(m, dx, dy):
    out = np.zeros_like(m)
    h, w = m.shape
    out[max(0, dy):min(h, h + dy), max(0, dx):min(w, w + dx)] = m[max(0, -dy):min(h, h - dy), max(0, -dx):min(w, w - dx)]
    return out


def pad(m, n):
    return np.pad(m, n)


def trim_cols(m):
    cols = np.where(m.any(axis=0))[0]
    if len(cols) == 0:
        return None
    return m[:, cols[0]:cols[-1] + 1]


def slant(m, k):
    """Leans the glyph by whole pixels, row by row, so every edge stays crisp."""
    h, w = m.shape
    extra = int(np.ceil(h * k))
    out = np.zeros((h, w + extra), bool)
    for r in range(h):
        s = int(round((h - 1 - r) * k))
        out[r, s:s + w] = m[r]
    return out


def gridiron(m, rows):
    m = pad(slant(m, 0.2), 2)
    h, w = m.shape
    img = np.zeros((h, w, 4), np.uint8)
    edge = np.zeros_like(m)
    for dx in (-1, 0, 1):
        for dy in (-1, 0, 1):
            edge |= shift(m, dx, dy)
    shadow = shift(edge, 1, 1) | shift(edge, 1, 2)
    img[shadow] = (10, 10, 18, 255)
    img[edge] = (22, 22, 34, 255)
    top, bottom = rows
    split = top + 2 + int((bottom - top) * 0.52)
    ys = np.arange(h)[:, None] * np.ones((1, w), int)
    img[m & (ys < split)] = (255, 255, 255, 255)
    img[m & (ys >= split)] = (196, 200, 214, 255)
    img[m & (ys == split)] = (150, 156, 176, 255)
    return img


def crown(m, rows):
    m = pad(m, 1)
    h, w = m.shape
    img = np.zeros((h + 1, w + 1, 4), np.uint8)
    big = np.zeros((h + 1, w + 1), bool)
    big[:h, :w] = m
    img[shift(big, 1, 1) & ~big] = (34, 24, 18, 230)
    img[big] = (228, 228, 228, 255)
    img[big & ~shift(big, 1, 1)] = (255, 255, 255, 255)
    img[big & ~shift(big, -1, -1)] = (166, 166, 166, 255)
    return img


# name: (file, size, small-capital size or None, treatment, extra spacing)
FACES = {
    "gridiron_big": ("impact.ttf", 27, None, gridiron, -4),
    "gridiron_head": ("impact.ttf", 17, None, gridiron, -4),
    "crown_big": ("palab.ttf", 25, 20, crown, -1),
    "crown_head": ("palab.ttf", 15, 12, crown, -1),
}


def bake(name, file, size, small, style, spacing):
    font = ImageFont.truetype(str(FONTS / file), size)
    little = ImageFont.truetype(str(FONTS / file), small) if small else None
    glyphs = MARKS + UPPER + (LOWER if small else "")
    raw = {}
    for ch in glyphs:
        if ch in LOWER:
            # A small capital sits on the same baseline as the full capitals.
            m = mask(little, ch.upper())
            a0, a1 = font.getmetrics()[0], little.getmetrics()[0]
            full = np.zeros((sum(font.getmetrics()), m.shape[1]), bool)
            rows = min(m.shape[0], full.shape[0] - (a0 - a1))
            full[a0 - a1:a0 - a1 + rows] = m[:rows]
            m = full
        else:
            m = mask(font, ch)
        raw[ch] = m
    used = np.zeros(raw["A"].shape[0], bool)
    for m in raw.values():
        used |= m.any(axis=1)
    r0, r1 = np.where(used)[0][[0, -1]]
    cap = np.where(raw["H"].any(axis=1))[0]
    cells = []
    for ch in glyphs:
        m = trim_cols(raw[ch][r0:r1 + 1])
        if m is None:
            m = np.zeros((r1 - r0 + 1, max(2, size // 4)), bool)
        cells.append(style(m, (cap[0] - r0, cap[-1] - r0)))
    h = max(c.shape[0] for c in cells)
    total = sum(c.shape[1] for c in cells) + len(cells) + 1
    sheet = Image.new("RGBA", (total, h), (0, 0, 0, 0))
    x = 0
    for c in cells:
        sheet.paste(Image.new("RGBA", (1, h), SEP), (x, 0))
        x += 1
        sheet.paste(Image.fromarray(c, "RGBA"), (x, 0))
        x += c.shape[1]
    sheet.paste(Image.new("RGBA", (1, h), SEP), (x, 0))
    ASSETS.mkdir(parents=True, exist_ok=True)
    sheet.save(ASSETS / f"font_{name}.png")
    return glyphs, spacing, h, bool(small)


def sample(name, glyphs, text):
    sheet = Image.open(ASSETS / f"font_{name}.png")
    px = np.array(sheet)
    seps = [x for x in range(sheet.width) if tuple(px[0, x]) == SEP]
    out, widths = [], 0
    for ch in text:
        i = glyphs.index(ch)
        cell = sheet.crop((seps[i] + 1, 0, seps[i + 1], sheet.height))
        out.append(cell)
        widths += cell.width + FACES[name][4]
    im = Image.new("RGBA", (widths + 8, sheet.height), (0, 0, 0, 0))
    x = 0
    for cell in out:
        im.alpha_composite(cell, (max(0, x), 0))
        x += cell.width + FACES[name][4]
    return im


def tint(im, c):
    a = np.array(im).astype(float)
    for k in range(3):
        a[..., k] = a[..., k] * c[k] / 255
    return Image.fromarray(a.astype(np.uint8), "RGBA")


def main():
    lines = ["-- Generated by pixel-art/gamefonts/build.py", "return {"]
    info = {}
    for name, spec in FACES.items():
        glyphs, spacing, h, mixed = bake(name, *spec)
        info[name] = glyphs
        esc = glyphs.replace("\\", "\\\\").replace('"', '\\"')
        lines.append(f'  {name} = {{ glyphs = "{esc}", spacing = {spacing}, height = {h}, mixed = {"true" if mixed else "false"} }},')
    lines += ["}", ""]
    (ASSETS / "fonts.lua").write_text("\n".join(lines), encoding="utf-8", newline="\n")

    prev = Image.new("RGBA", (330, 190), (26, 28, 44, 255))
    prev.paste(Image.new("RGBA", (330, 95), (56, 150, 84, 255)), (0, 0))
    prev.paste(Image.new("RGBA", (330, 95), (62, 44, 34, 255)), (0, 95))
    prev.alpha_composite(tint(sample("gridiron_big", info["gridiron_big"], "GRIDIRON DYNASTY"), (255, 205, 117)), (6, 4))
    prev.alpha_composite(sample("gridiron_head", info["gridiron_head"], "WEEK 12 MW 24-17 QB"), (6, 42))
    prev.alpha_composite(tint(sample("gridiron_head", info["gridiron_head"], "0123456789 TOUCHDOWN!"), (228, 59, 68)), (6, 66))
    prev.alpha_composite(tint(sample("crown_big", info["crown_big"], "Crown & Country"), (230, 180, 34)), (6, 99))
    prev.alpha_composite(tint(sample("crown_head", info["crown_head"], "Town Ledger  Turn 12  2780 BC"), (246, 231, 193)), (6, 136))
    prev.alpha_composite(tint(sample("crown_head", info["crown_head"], "THE REALM 0123456789"), (255, 205, 117)), (6, 160))
    prev.resize((prev.width * 3, prev.height * 3), Image.NEAREST).save(HERE / "preview.png")


main()
