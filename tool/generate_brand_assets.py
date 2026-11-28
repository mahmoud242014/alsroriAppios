#!/usr/bin/env python3
"""Builds the Alsrori icons, launch images and in-app logo from the website logo.

Source: tool/brand/alsrori_logo_b64_part*.txt, a base64 copy (lossy WebP, 1400 px, transparent) of the
website logo https://alsrori.com/content/uploads/photos/2026/09/alsrori_logo_v6.webp
It is kept in the repo, so builds never depend on the live site.
Run from the project root before `flutter pub get`. Needs Pillow (CI pins pillow==11.3.0).
Pass a local image path as the first argument to use it instead of the stored copy.
"""
import glob
import io
import os
import sys
import base64

from PIL import Image, ImageDraw

SOURCE_B64 = "tool/brand/alsrori_logo_b64_part*.txt"


def load_source():
    if len(sys.argv) > 1:
        return Image.open(sys.argv[1]).convert("RGBA")
    text = ""
    for name in sorted(glob.glob(SOURCE_B64)):
        with open(name) as f:
            text += f.read()
    data = base64.b64decode("".join(text.split()))
    return Image.open(io.BytesIO(data)).convert("RGBA")


def trimmed(src):
    # Ignore stray, almost invisible pixels: count only rows and columns with solid pixels.
    alpha = src.getchannel("A").point(lambda v: 255 if v > 128 else 0)
    w, h = alpha.size
    px = alpha.load()
    rows = [y for y in range(h) if sum(1 for x in range(w) if px[x, y]) >= 3]
    cols = [x for x in range(w) if sum(1 for y in range(h) if px[x, y]) >= 3]
    pad = 8
    box = (max(0, cols[0] - pad), max(0, rows[0] - pad), min(w, cols[-1] + pad), min(h, rows[-1] + pad))
    return src.crop(box)


def scaled(img, width):
    return img.resize((width, round(img.height * width / img.width)), Image.LANCZOS)


def gradient(size):
    g = Image.new("RGB", (size, size))
    px = g.load()
    for y in range(size):
        t = y / (size - 1)
        c = (int(255 - 19 * t), int(255 - 22 * t), 255)
        for x in range(size):
            px[x, y] = c
    return g


def icon_master(logo, size=1024, frac=0.78):
    bg = gradient(size).convert("RGBA")
    l = scaled(logo, int(size * frac))
    bg.alpha_composite(l, ((size - l.width) // 2, (size - l.height) // 2))
    return bg.convert("RGB")


def main():
    logo = trimmed(load_source())
    os.makedirs("assets/images/brand", exist_ok=True)
    scaled(logo, 1200).save("assets/images/brand/alsrori_logo.png")

    master = icon_master(logo)
    for f in glob.glob("ios/Runner/Assets.xcassets/AppIcon.appiconset/*.png"):
        size = Image.open(f).size
        master.resize(size, Image.LANCZOS).save(f)

    launch = "ios/Runner/Assets.xcassets/LaunchImage.imageset"
    for name, width in (("LaunchImage.png", 168), ("LaunchImage@2x.png", 336), ("LaunchImage@3x.png", 504)):
        scaled(logo, width).save(os.path.join(launch, name))

    densities = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}
    for key, m in densities.items():
        base = f"android/app/src/main/res/mipmap-{key}/"
        px = round(48 * m)
        square = icon_master(logo, 512).resize((px, px), Image.LANCZOS)
        square.save(base + "ic_launcher.webp", quality=95)
        rd = square.convert("RGBA")
        mask = Image.new("L", (px * 4, px * 4), 0)
        ImageDraw.Draw(mask).ellipse((0, 0, px * 4 - 1, px * 4 - 1), fill=255)
        rd.putalpha(mask.resize((px, px), Image.LANCZOS))
        rd.save(base + "ic_launcher_round.webp", quality=95)
        fp = round(108 * m)
        l = scaled(logo, round(fp * 0.60))
        fg = Image.new("RGBA", (fp, fp), (0, 0, 0, 0))
        fg.alpha_composite(l, ((fp - l.width) // 2, (fp - l.height) // 2))
        fg.save(base + "ic_launcher_foreground.webp", quality=95)

    os.makedirs("android/app/src/main/res/drawable-nodpi", exist_ok=True)
    scaled(logo, 720).save("android/app/src/main/res/drawable-nodpi/launch_logo.png")
    print("brand assets generated from", SOURCE_B64 if len(sys.argv) < 2 else sys.argv[1])


if __name__ == "__main__":
    main()
