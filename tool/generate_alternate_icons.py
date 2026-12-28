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
    # each icon has its own glass, not one colour behind five backgrounds
    "default": (56, 189, 248),    # sky blue
    "dark": (124, 58, 237),       # deep violet
    "gradient": (236, 72, 153),   # pink, blended into indigo across the mark
    "pink": (255, 45, 110),       # hot pink
    "clear": (226, 232, 240),     # no fill: glass edges only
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


def glass(mark, key):
    """The mark as a slab of glass: a thick edge, an inner shadow, a lit rim, and a specular streak.

    Every layer is clipped to the mark's own alpha, so the letters keep their exact shape: the depth
    is in the material, never in the word.
    """
    w, h = mark.size
    alpha = mark.getchannel("A")
    colour = GLASS[key]
    body = _tint(mark, colour, (94, 114, 228) if key == "gradient" else None)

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

    # 1. default: sky-blue glass on the project's gradient
    icons["default"] = _compose(brand_gradient(), glass(mark, "default"))

    # 2. dark: deep-violet glass on charcoal
    icons["dark"] = _compose(Image.new("RGBA", (SIZE, SIZE), DARK), glass(mark, "dark"))

    # 3. gradient: pink into indigo, both in the glass and behind it
    icons["gradient"] = _compose(brand_gradient(), glass(mark, "gradient"))

    # 4. pink: hot-pink glass on hot pink
    icons["pink"] = _compose(Image.new("RGBA", (SIZE, SIZE), PINK), glass(mark, "pink"))

    # 5. clear: no fill, the glass edges alone
    icons["clear"] = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    g = glass(mark, "clear")
    icons["clear"].alpha_composite(g, ((SIZE - g.width) // 2, (SIZE - g.height) // 2))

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
