#!/usr/bin/env python3
"""The five home-screen icons a member can choose from, generated from the Alsrori logo.

Everything here is the project's own mark: no other company's icon is copied, recoloured or
traced. Each file is a full 1024x1024 square with no rounded corners and no text, because the
phone's launcher applies its own mask and the store rejects a baked corner.

Run from the project root:  python3 tool/generate_alternate_icons.py
Needs Pillow. The logo comes from tool/brand/alsrori_logo_b64_part*.txt, the same stored copy
the brand-asset step uses, so this never depends on the live site.
"""
import os

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageOps

from generate_brand_assets import gradient, load_source, scaled, trimmed

SIZE = 1024
# the mark keeps a fifth of the canvas as breathing room on every side
MARK_FRACTION = 0.78
OUT = "assets/app_icons"

DARK = (14, 15, 18, 255)
PINK = (255, 45, 110, 255)


def _mark(logo, size=SIZE, fraction=MARK_FRACTION):
    return scaled(logo, int(size * fraction))


def brand_gradient(size=SIZE):
    """The site's own two brand colours, pink into indigo, corner to corner."""
    start, end = (255, 45, 110), (94, 114, 228)
    g = Image.new("RGB", (size, size))
    px = g.load()
    for y in range(size):
        for x in range(size):
            t = (x + y) / (2 * (size - 1))
            px[x, y] = tuple(round(start[i] + (end[i] - start[i]) * t) for i in range(3))
    return g.convert("RGBA")


GLASS = {
    # the background is the same in all five glass icons; the mark is what changes colour
    "blue": (56, 189, 248),
    "violet": (139, 92, 246),
    "red": (239, 68, 68),
    "silver": (150, 162, 178),
}

BASE_ICON = "ios/Runner/Assets.xcassets/AppIcon.appiconset/1024.png"

# polished metals: shadow, body, highlight. A metal reads from its ramp, not from one flat colour.
METAL = {
    # deepened so the metal still reads on a white tile at 60 px: a pale gold on white disappears
    "goldmetal": ((120, 88, 12), (204, 160, 38), (255, 240, 186)),
    "rosegold": ((138, 68, 68), (219, 140, 126), (255, 220, 212)),
}


def _tint(mark, colour, second=None):
    """The mark's own shape, coloured: luminance keeps the lettering readable, the hue is the glass."""
    grey = mark.convert("L")
    base = ImageOps.colorize(grey, black=(0, 0, 0), white=colour).convert("RGBA")
    base.putalpha(mark.getchannel("A"))
    if second is not None:
        w, h = mark.size
        blend = Image.new("RGBA", (w, h), (0, 0, 0, 0))
        bp = blend.load()
        for x in range(w):
            t = x / max(1, w - 1)
            c = tuple(round(colour[i] + (second[i] - colour[i]) * t) for i in range(3))
            for y in range(h):
                bp[x, y] = c + (255,)
        blended = Image.composite(blend, Image.new("RGBA", (w, h), (0, 0, 0, 0)), mark.getchannel("A"))
        base = Image.blend(base, blended, 0.55)
        base.putalpha(mark.getchannel("A"))
    return base


def metal(mark, key):
    """The mark as a polished metal: a three-stop ramp on its own luminance, a tight specular band,
    and a hard rim. The letters are the logo's own; only the material changes."""
    lo, mid, hi = METAL[key]
    alpha = mark.getchannel("A")
    grey = mark.convert("L")

    ramp = Image.new("RGB", (256, 1))
    rp = ramp.load()
    for i in range(256):
        t = i / 255
        if t < 0.5:
            u = t / 0.5
            c = tuple(round(lo[k] + (mid[k] - lo[k]) * u) for k in range(3))
        else:
            u = (t - 0.5) / 0.5
            c = tuple(round(mid[k] + (hi[k] - mid[k]) * u) for k in range(3))
        rp[i, 0] = c
    # colour the grey through the ramp
    lut = [ramp.getpixel((i, 0)) for i in range(256)]
    r = grey.point([c[0] for c in lut])
    g = grey.point([c[1] for c in lut])
    b = grey.point([c[2] for c in lut])
    body = Image.merge("RGBA", (r, g, b, alpha))

    w, h = mark.size
    out = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    shadow = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    shadow.putalpha(alpha.filter(ImageFilter.GaussianBlur(max(2, w // 110))).point(lambda v: int(v * 0.40)))
    out.alpha_composite(shadow, (0, max(1, h // 140)))
    out.alpha_composite(body)

    # a narrow specular band: metals show one sharp streak, not a wide wash
    streak = Image.new("RGBA", (w, h), (255, 255, 255, 0))
    sp = streak.load()
    for y in range(h):
        t = max(0.0, 1.0 - abs((y / h) - 0.34) / 0.07)
        a = int(255 * (t ** 3))
        if a:
            for x in range(w):
                sp[x, y] = (255, 252, 240, a)
    streak.putalpha(ImageChops.multiply(streak.getchannel("A"), alpha))
    out.alpha_composite(streak)

    # the rim: a hard bright edge, which is what makes it read as cut metal
    inner = alpha.filter(ImageFilter.MinFilter(max(3, (w // 260) * 2 + 1)))
    band = ImageChops.subtract(alpha, inner)
    rim = Image.new("RGBA", (w, h), (255, 250, 235, 0))
    rim.putalpha(band.point(lambda v: int(v * 0.9)))
    out.alpha_composite(rim)
    return out


def glass(mark, key):
    """The mark as a slab of glass: a thick edge, an inner shadow, a lit rim, and a specular streak.

    Every layer is clipped to the mark's own alpha, so the letters keep their exact shape: the depth
    is in the material, never in the word.
    """
    w, h = mark.size
    alpha = mark.getchannel("A")
    colour = GLASS[key]
    body = _tint(mark, colour)

    out = Image.new("RGBA", (w, h), (0, 0, 0, 0))

    # the shadow the slab sits on
    shadow = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    shadow.putalpha(alpha.filter(ImageFilter.GaussianBlur(max(2, w // 80))).point(lambda v: int(v * 0.5)))
    out.alpha_composite(shadow, (0, max(1, h // 90)))

    # the thickness: the same mark, darker, stepped behind the face, which is what makes it a block
    step = max(2, w // 150)
    for i in range(step * 3, 0, -1):
        dark = Image.new("RGBA", (w, h), (0, 0, 0, 0))
        edge = body.point(lambda v: int(v * 0.55))
        edge.putalpha(alpha)
        dark.alpha_composite(edge)
        out.alpha_composite(dark, (i // 2, i))

    # the face, then the inner shadow along its lower edges
    out.alpha_composite(body)
    inner = alpha.filter(ImageFilter.MinFilter(max(3, (w // 160) * 2 + 1)))
    band = ImageChops.subtract(alpha, inner)
    lower = ImageChops.multiply(band, Image.linear_gradient("L").rotate(180).resize((w, h)))
    shade = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    shade.putalpha(lower.point(lambda v: int(v * 0.55)))
    out.alpha_composite(shade)

    # the lit rim on the upper edges
    upper = ImageChops.multiply(band, Image.linear_gradient("L").resize((w, h)))
    lit = Image.new("RGBA", (w, h), (255, 255, 255, 0))
    lit.putalpha(upper.point(lambda v: int(v * 0.95)))
    out.alpha_composite(lit)

    # the specular streak across the top of the letters
    streak = Image.new("RGBA", (w, h), (255, 255, 255, 0))
    sp = streak.load()
    for y in range(h):
        t = max(0.0, 1.0 - abs((y / h) - 0.28) / 0.22)
        a = int(235 * (t ** 2))
        if a:
            for x in range(w):
                sp[x, y] = (255, 255, 255, a)
    streak.putalpha(ImageChops.multiply(streak.getchannel("A"), alpha))
    out.alpha_composite(streak)

    return out


def _compose(background, mark):
    canvas = background.copy()
    canvas.alpha_composite(mark, ((SIZE - mark.width) // 2, (SIZE - mark.height) // 2))
    return canvas


def build(logo):
    """The five, in the order the screen shows them."""
    mark = _mark(logo)
    # a solid white silhouette of the mark, taken from its own alpha: the logo's own shape, one
    # colour, so it reads on any background without inventing a different mark
    white = Image.new("RGBA", mark.size, (255, 255, 255, 255))
    white.putalpha(mark.getchannel("A"))

    icons = {}

    # 1. the base icon: the app's own mark, in its own colours, on the same white tile as the
    #    rest. The stored 1024.png has a transparent background, which on a phone shows as black;
    #    the client asked for one white background across all seven, so the mark is re-laid on
    #    white at the same size and position as the coloured ones and nothing is recoloured.
    #    tool/brand/ keeps the original file untouched for the launcher itself.
    back = Image.new("RGBA", (SIZE, SIZE), (255, 255, 255, 255))
    icons["base"] = _compose(back, _mark(logo))

    # 2-6. the same background, the glass mark carrying the colour that changes
    for key in ("blue", "violet", "red", "silver"):
        icons[key] = _compose(back, glass(mark, key))
    for key in ("goldmetal", "rosegold"):
        icons[key] = _compose(back, metal(mark, key))

    return icons


def main():
    logo = trimmed(load_source())
    os.makedirs(OUT, exist_ok=True)
    icons = build(logo)
    for name, image in icons.items():
        image.convert("RGBA").save(os.path.join(OUT, f"{name}.png"))
        # the small size the picker draws, so the screen never decodes a 1024 for a 72 dp tile
        image.convert("RGBA").resize((216, 216), Image.LANCZOS).save(os.path.join(OUT, f"{name}_216.png"))
    print("wrote", ", ".join(sorted(icons)), "to", OUT)


if __name__ == "__main__":
    main()
