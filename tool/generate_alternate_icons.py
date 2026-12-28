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


def glass(mark):
    """The same mark in a glass material: a hard top highlight, a lit rim, a soft drop shadow.

    Every effect is clipped to the mark's own alpha, so the letters keep their exact shape and the
    word is untouched. The glass reads through the highlight and the rim, not through colour, which
    is what keeps it from looking like plastic.
    """
    w, h = mark.size
    alpha = mark.getchannel("A")

    out = Image.new("RGBA", (w, h), (0, 0, 0, 0))

    # the soft shadow the mark sits on, never heavy
    shadow = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    shadow.putalpha(alpha.filter(ImageFilter.GaussianBlur(max(2, w // 90))).point(lambda v: int(v * 0.45)))
    out.alpha_composite(shadow, (0, max(1, h // 120)))

    body = mark.copy()

    # the highlight: bright at the top of every letter, gone by the middle
    hi = Image.new("RGBA", (w, h), (255, 255, 255, 0))
    hp = hi.load()
    for y in range(h):
        t = max(0.0, 1.0 - (y / (h * 0.55)))
        a = int(200 * (t ** 1.6))
        if a:
            for x in range(w):
                hp[x, y] = (255, 255, 255, a)
    hi.putalpha(ImageChops.multiply(hi.getchannel("A"), alpha))
    body.alpha_composite(hi)

    # the rim: the outer band of the mark, lit, which is what makes an edge read as glass
    inner = alpha.filter(ImageFilter.MinFilter(max(3, (w // 220) * 2 + 1)))
    band = ImageChops.subtract(alpha, inner).point(lambda v: int(v * 0.85))
    rim = Image.new("RGBA", (w, h), (255, 255, 255, 0))
    rim.putalpha(band)
    body.alpha_composite(rim)

    out.alpha_composite(body)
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
    white = glass(white)

    icons = {}

    # 1. the default: the logo on the project's own gradient, the icon the app already ships
    icons["default"] = _compose(brand_gradient(), mark)

    # 2. dark: the light mark on charcoal
    icons["dark"] = _compose(Image.new("RGBA", (SIZE, SIZE), DARK), mark)

    # 3. gradient: the site's gradient, and the mark in white so it reads on every stop of it
    icons["gradient"] = _compose(brand_gradient(), white)

    # 4. pink: the secondary brand colour
    icons["pink"] = _compose(Image.new("RGBA", (SIZE, SIZE), PINK), white)

    # 5. clear: the mark alone, transparent, for a launcher that wants its own backdrop
    icons["clear"] = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    icons["clear"].alpha_composite(mark, ((SIZE - mark.width) // 2, (SIZE - mark.height) // 2))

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
